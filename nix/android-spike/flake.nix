{
  description = "SPIKE plan 1507: Android NDK/SDK and Crystal cross-build (lane-droid, not for merge)";
  # The same nixpkgs rev burl's flake.lock pins (b7c2ada9).
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/b7c2ada94fe99c15b0dbcf4d11fd7850b957a436";
  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      lib = nixpkgs.lib;
      # Every unfree name the build asks for is traced, so the allowance
      # can be written down exactly.
      config = {
        allowUnfreePredicate = p: builtins.trace "UNFREE-ALLOWED ${lib.getName p}" true;
        android_sdk.accept_license = true;
      };
      # burl's own compiler: the same overlay burl's flake.nix applies
      # (Crystal 1.21.0 from nixpkgs PR 563879, in nix/crystal-pr/). Without
      # it this flake built with nixpkgs' 1.19.1, not what burl ships.
      pkgs = import nixpkgs {
        inherit system config;
        overlays = [ (final: prev: {
          crystal = (final.callPackage ../crystal-pr/default.nix { }).crystal_1_21;
        }) ];
      };
      android = pkgs.androidenv.composeAndroidPackages {
        # Paul's phone, an SM-S921U, runs Android 17 (API 37): compile
        # against that platform. Native code targets API 35, the highest
        # NDK r27 knows (meta/platforms.json max 35).
        platformVersions = [ "37.0" ];
        buildToolsVersions = [ "37.0.0" ];
        includeNDK = true;
        # The NDK pkgsCross.aarch64-android-prebuilt uses, so one NDK is
        # downloaded rather than two (the default would be r29).
        ndkVersions = [ "27.0.12077973" ];
        # The legacy `tools` and cmake each pull pkgsi686Linux deps
        # (an i686 ncurses5 that builds from source); neither is needed.
        toolsVersion = null;
        includeCmake = false;
        abiVersions = [ "arm64-v8a" ];
        includeEmulator = false;
        includeSystemImages = false;
      };
      c = pkgs.pkgsCross.aarch64-android-prebuilt;
      xcc = "${c.stdenv.cc}/bin/aarch64-unknown-linux-android-cc";
      gc = c.boehmgc;
      # sealloc calls secure_getenv (not in bionic); libtool's version script
      # names _init/_fini, which lld refuses unless told otherwise.
      pcre2 = (c.pcre2.override { withJitSealloc = false; }).overrideAttrs (o: {
        configureFlags = o.configureFlags ++ [ "LDFLAGS=-Wl,--undefined-version" ];
      });
      # Native code targets API 35 (NDK r27's highest); 16 KB pages so
      # the .so loads on a 16 KB-page kernel too.
      crystalTarget = "aarch64-linux-android35";
      soFlags = "-Wl,-z,max-page-size=16384";

      # Q2: a Crystal program with no C main, linked as a JNI library.
      droidlib = pkgs.stdenv.mkDerivation {
        name = "libburldroid";
        src = ./crystal;
        nativeBuildInputs = [ pkgs.crystal ];
        buildPhase = ''
          export HOME=$TMPDIR CRYSTAL_CACHE_DIR=$TMPDIR/crystal-cache
          crystal build --cross-compile --target ${crystalTarget} --release droidlib.cr -o droidlib
          ${xcc} -shared -o libburldroid.so droidlib.o -Wl,-soname,libburldroid.so ${soFlags} \
            -L${gc}/lib -L${lib.getLib pcre2}/lib -lgc -lpcre2-8 -ldl
          crystal build --cross-compile --target ${crystalTarget} hello.cr -o hello
          ${xcc} hello.o -o hello -rdynamic ${soFlags} \
            -L${gc}/lib -L${lib.getLib pcre2}/lib -lgc -lpcre2-8 -ldl
        '';
        installPhase = ''
          mkdir -p $out/lib $out/bin
          cp libburldroid.so ${gc}/lib/libgc.so ${lib.getLib pcre2}/lib/libpcre2-8.so $out/lib/
          cp hello $out/bin/
        '';
      };

      # Q2, stepped up: burl-mcp (the whole backend: Database, notes,
      # blocks, merkle, import and drain, every MCP tool) linked as an
      # Android executable. The same vendored shards burl's own build
      # uses, with cmark's archives swapped for the cross-built ones.
      xsqlite = (c.sqlite.override { tcl = pkgs.tcl; }).overrideAttrs (o: {
        configureFlags = map (f: if lib.hasPrefix "--with-tcl" f then "--disable-tcl" else f) o.configureFlags;
      });
      xopenssl = c.openssl.override { enableKTLS = false; };
      xcmark = c.cmark-gfm;
      burlMcp = pkgs.stdenv.mkDerivation {
        name = "burl-mcp-android";
        src = lib.fileset.toSource {
          root = ../../backend;
          fileset = lib.fileset.unions [
            ../../backend/src ../../backend/shard.yml ../../backend/shard.lock ../../backend/db/schema.sql
          ];
        };
        nativeBuildInputs = [ pkgs.crystal ];
        buildPhase = ''
          export HOME=$TMPDIR CRYSTAL_CACHE_DIR=$TMPDIR/crystal-cache
          ${(import ../../backend/shards.nix { inherit pkgs lib; }).vendorShards}
          chmod -R u+w lib/cmark/ext
          cp -f ${xcmark}/lib/libcmark-gfm.a ${xcmark}/lib/libcmark-gfm-extensions.a lib/cmark/ext/
          export BURL_VERSION=android-spike
          crystal build --cross-compile --target ${crystalTarget} --release src/mcp.cr -o burl-mcp > link-cmd.txt
          cat link-cmd.txt
          ${xcc} burl-mcp.o -o burl-mcp -rdynamic ${soFlags} \
            lib/cmark/ext/libcmark-gfm-extensions.a lib/cmark/ext/libcmark-gfm.a \
            -L${lib.getLib xsqlite}/lib -L${lib.getLib xopenssl}/lib -L${gc}/lib -L${lib.getLib pcre2}/lib \
            -lsqlite3 -lssl -lcrypto -lpcre2-8 -lgc -lz -ldl -lm -Wl,--error-limit=0
        '';
        installPhase = ''
          mkdir -p $out/bin $out/lib
          cp burl-mcp link-cmd.txt $out/bin/
          for l in ${lib.getLib xsqlite}/lib/libsqlite3.so ${lib.getLib xopenssl}/lib/libssl.so ${lib.getLib xopenssl}/lib/libcrypto.so \
                   ${gc}/lib/libgc.so ${lib.getLib pcre2}/lib/libpcre2-8.so; do
            cp -L $l $out/lib/
          done
        '';
      };

      # The first real slice (burl-coordinator, 2026-11-18): every C
      # library as a static archive, all linked into one libburl.so, so
      # the APK carries a single native file. An APK installs only files
      # named lib*.so, and openssl's shared sonames are libssl.so.3.
      pic = o: { configureFlags = (o.configureFlags or [ ]) ++ [ "--with-pic" ]; };
      sgc = (gc.override { enableStatic = true; }).overrideAttrs pic;
      spcre2 = pcre2.overrideAttrs (o: (pic o) // { dontDisableStatic = true; });
      ssqlite = xsqlite.overrideAttrs (o: { dontDisableStatic = true; });
      sopenssl = c.openssl.override { enableKTLS = false; static = true; };
      szlib = c.zlib.static;
      libburl = pkgs.stdenv.mkDerivation {
        name = "libburl-android";
        src = lib.fileset.toSource {
          root = ../../backend;
          fileset = lib.fileset.unions [
            ../../backend/src ../../backend/shard.yml ../../backend/shard.lock ../../backend/db/schema.sql
          ];
        };
        nativeBuildInputs = [ pkgs.crystal ];
        buildPhase = ''
          export HOME=$TMPDIR CRYSTAL_CACHE_DIR=$TMPDIR/crystal-cache
          ${(import ../../backend/shards.nix { inherit pkgs lib; }).vendorShards}
          chmod -R u+w lib/cmark/ext src
          cp -f ${xcmark}/lib/libcmark-gfm.a ${xcmark}/lib/libcmark-gfm-extensions.a lib/cmark/ext/
          cp ${./crystal/libburl.cr} src/libburl.cr
          export BURL_VERSION=android-spike
          crystal build --cross-compile --target ${crystalTarget} --release src/libburl.cr -o libburl
          for a in ${lib.getLib ssqlite}/lib/libsqlite3.a ${lib.getLib sopenssl}/lib/libssl.a \
                   ${lib.getLib sopenssl}/lib/libcrypto.a ${lib.getLib sgc}/lib/libgc.a \
                   ${lib.getLib spcre2}/lib/libpcre2-8.a ${szlib}/lib/libz.a; do
            test -f "$a" || { echo "MISSING static archive: $a"; exit 1; }
          done
          # --exclude-libs,ALL keeps the archives' symbols out of the
          # dynamic table: only JNI_OnLoad and the Java_ functions export.
          ${xcc} -shared -o libburl.so libburl.o -Wl,-soname,libburl.so ${soFlags} \
            -Wl,--exclude-libs,ALL -Wl,--gc-sections \
            lib/cmark/ext/libcmark-gfm-extensions.a lib/cmark/ext/libcmark-gfm.a \
            ${lib.getLib ssqlite}/lib/libsqlite3.a \
            ${lib.getLib sopenssl}/lib/libssl.a ${lib.getLib sopenssl}/lib/libcrypto.a \
            ${lib.getLib spcre2}/lib/libpcre2-8.a ${lib.getLib sgc}/lib/libgc.a ${szlib}/lib/libz.a \
            -ldl -lm -Wl,--error-limit=0
        '';
        installPhase = "mkdir -p $out/lib && cp libburl.so $out/lib/";
      };

      # Q4: an APK without gradle: kotlinc, d8, aapt2, zipalign, apksigner.
      sdkRoot = "${android.androidsdk}/libexec/android-sdk";
      apkStatic = mkApk { name = "burl-spike-static"; libdir = "${libburl}/lib"; libName = "burl"; };
      apk = mkApk { name = "burl-spike"; libdir = "${droidlib}/lib"; libName = "burldroid"; };
      mkApk = { name, libdir, libName }: pkgs.stdenv.mkDerivation {
        name = "${name}-apk";
        src = ./app;
        postPatch = ''
          substituteInPlace src/co/burl/droid/MainActivity.kt \
            --replace-fail 'System.loadLibrary("burldroid")' 'System.loadLibrary("${libName}")'
        '';
        nativeBuildInputs = [ pkgs.kotlin pkgs.jdk17 pkgs.zip pkgs.unzip ];
        buildPhase = ''
          export HOME=$TMPDIR
          BT=$(echo ${sdkRoot}/build-tools/*)
          JAR=$(echo ${sdkRoot}/platforms/*/android.jar)
          KSTD=$(echo ${pkgs.kotlin}/lib/kotlin-stdlib.jar)
          kotlinc -no-reflect -jvm-target 17 -cp "$JAR" src -d classes.jar
          mkdir dex
          $BT/d8 --release --min-api 35 --lib "$JAR" --output dex classes.jar "$KSTD"
          $BT/aapt2 link -o base.apk -I "$JAR" --manifest AndroidManifest.xml \
            --min-sdk-version 35 --target-sdk-version 37 --version-code 1 --version-name 0.0.1
          (cd dex && zip -q ../base.apk classes*.dex)
          mkdir -p lib/arm64-v8a && cp ${libdir}/*.so lib/arm64-v8a/
          zip -q -0 base.apk lib/arm64-v8a/*.so
          $BT/zipalign -P 16 -f 4 base.apk aligned.apk
          # A throwaway key made in the build: it is in the store, readable
          # by anyone on this machine. Fine for a spike, never for release.
          keytool -genkeypair -keystore spike.jks -storepass spikespike -keypass spikespike \
            -alias spike -keyalg RSA -keysize 2048 -validity 365 -dname CN=burl-spike
          $BT/apksigner sign --ks spike.jks --ks-pass pass:spikespike --out ${name}.apk aligned.apk
          $BT/apksigner verify --print-certs ${name}.apk
        '';
        installPhase = "mkdir -p $out && cp ${name}.apk $out/";
      };
    in {
      packages.${system} = {
        sdk = android.androidsdk;
        ndk = android.ndk-bundle;
        inherit droidlib apk burlMcp libburl apkStatic;
      };
      legacyPackages.${system} = {
        inherit pkgs android;
        # Q3: the C libraries burl-backend links, cross-built against the
        # NDK's prebuilt toolchain (nixpkgs' own Android cross set).
        cross = let c = pkgs.pkgsCross.aarch64-android-prebuilt; in {
          inherit (c) boehmgc cmark-gfm zlib;
          cc = c.stdenv.cc;
          # As nixpkgs has them, these three fail (q13-build.log, 2026-11-18):
          #  pcre2: sljit's sealloc calls secure_getenv, which bionic lacks.
          inherit pcre2;
          #  openssl: include/internal/ktls.h is not Android-clean
          #  (setsockopt, SOL_TCP, struct msghdr undeclared).
          openssl = c.openssl.override { enableKTLS = false; };
          #  sqlite: --with-tcl cross-builds tcl, whose tzdata fails on
          #  bionic (typedef timezone_t, issetugid). burl needs no tcl.
          sqlite = (c.sqlite.override { tcl = pkgs.tcl; }).overrideAttrs (o: {
            configureFlags = map (f: if lib.hasPrefix "--with-tcl" f then "--disable-tcl" else f) o.configureFlags;
          });
          # The originals, kept so the failure stays reproducible.
          orig = { inherit (c) pcre2 openssl sqlite; };
        };
        # An x86_64 emulator, for pricing and an ARM-translation smoke run
        # only: Paul's phone is the real test.
        emu = (pkgs.androidenv.composeAndroidPackages {
          platformVersions = [ "37.0" ];
          toolsVersion = null;
          includeCmake = false;
          includeEmulator = true;
          includeSystemImages = true;
          systemImageTypes = [ "google_apis" ];
          abiVersions = [ "x86_64" ];
        }).androidsdk;
      };
    };
}
