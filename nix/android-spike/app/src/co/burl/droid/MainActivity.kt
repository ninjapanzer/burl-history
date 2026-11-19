package co.burl.droid

import android.app.Activity
import android.os.Bundle
import android.util.Log
import android.webkit.WebView

// Spike for plan 1507: one JNI call into a Crystal shared library, shown in
// a WebView, which is stack A's drawing surface.
class MainActivity : Activity() {
    external fun hello(): String

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        System.loadLibrary("burldroid")
        val text = hello()
        Log.i("burl-spike", text)
        val web = WebView(this)
        web.loadData("<html><body><h1>burl spike</h1><p id='r'>" + text + "</p></body></html>", "text/html", "utf-8")
        setContentView(web)
    }
}
