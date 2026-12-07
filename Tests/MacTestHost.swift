#if os(macOS)
import Foundation

/// `ci/test-local.sh` runs the tests inside SwiftPM's helper, a process with no bundle id,
/// and PencilKit traps when it saves its state under a nil id. Call before touching ink.
let macTestHostHasBundleID: Void = {
    let info = unsafeBitCast(CFBundleGetInfoDictionary(CFBundleGetMainBundle()), to: CFMutableDictionary.self)
    CFDictionarySetValue(info, Unmanaged.passUnretained(kCFBundleIdentifierKey).toOpaque(),
                         Unmanaged.passUnretained("study.seder.notebook.tests" as CFString).toOpaque())
}()
#else
let macTestHostHasBundleID: Void = ()
#endif
