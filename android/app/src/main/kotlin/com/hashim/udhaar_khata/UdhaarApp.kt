package com.hashim.udhaar_khata

import android.app.Application

// Starts before anything else in the app.
class UdhaarApp : Application() {
    override fun onCreate() {
        // Firestore talks to Google over gRPC, which tries the server's
        // addresses ONE BY ONE, the IPv6 ones first. On many phones IPv6
        // leads nowhere (e.g. only the "Wi-Fi calling" tunnel has an IPv6
        // address): each try then hangs, Firestore gives up after 10
        // seconds and says "offline", although the internet is fine.
        //
        // These switches make gRPC race the addresses like browsers do
        // ("Happy Eyeballs", RFC 8305): IPv4 is tried 0.25 seconds after
        // IPv6, and the first that answers wins. They are read once, when
        // Firestore first connects, so they must be set before that.
        System.setProperty("GRPC_EXPERIMENTAL_ENABLE_NEW_PICK_FIRST", "true")
        System.setProperty("GRPC_PF_USE_HAPPY_EYEBALLS", "true")
        super.onCreate()
    }
}
