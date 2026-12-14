import Darwin
import Foundation

// Harden the out-of-process JS worker before executing any untrusted plugin code:
// disable core dumps and cap open file descriptors per worker process.
var coreLimit = rlimit(rlim_cur: 0, rlim_max: 0)
_ = setrlimit(RLIMIT_CORE, &coreLimit)
var nofileLimit = rlimit(rlim_cur: 256, rlim_max: 256)
_ = setrlimit(RLIMIT_NOFILE, &nofileLimit)

JSCWorkerExecutable.run()
