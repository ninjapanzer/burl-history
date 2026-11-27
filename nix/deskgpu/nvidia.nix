# The NVIDIA driver version the desktop's kernel module runs, and the hash
# of NVIDIA's installer for that version (plan 1857, DESKGPU). The bench's
# NVIDIA userspace is built from these, and it works only with a kernel
# module of exactly this version, so this file changes when the desktop's
# driver does, and the hardware bench refuses to run when they differ.
#
# Both are null until the driver is installed on the desktop (see
# desk-setup.md). Read the version off the desktop's
# /proc/driver/nvidia/version; the hash is what nix prints for
# https://download.nvidia.com/XFree86/Linux-x86_64/<version>/NVIDIA-Linux-x86_64-<version>.run
#
# acceptLicense is Paul's answer to NVIDIA's driver license, which nixpkgs
# asks for before it builds the userspace
# (https://www.nvidia.com/content/DriverDownloads/licence.php?lang=us).
{
  version = null;
  sha256_64bit = null;
  acceptLicense = false;
}
