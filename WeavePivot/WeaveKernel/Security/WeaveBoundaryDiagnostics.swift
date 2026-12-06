import Darwin
import Foundation
import os

/// Low-cardinality boundary domains for structured, privacy-redacted failure diagnostics (`ADR-006`, Stage 3 Wave 2).
public enum WeaveBoundaryDomain: String, Sendable, Equatable, CaseIterable {
    case xpc
    case jsc
    case sqlite
    case settings
    case workflow
    case plugin
    case thumbnail

    var loggerCategory: String {
        "Boundary.\(rawValue)"
    }
}

/// Redacted diagnostic record emitted when a boundary operation fails after benign suppression checks.
public struct WeaveBoundaryDiagnosticEvent: Sendable, Equatable {
    public let domain: WeaveBoundaryDomain
    public let operation: String
    public let errorType: String
    public let errorDomain: String
    public let errorCode: Int
    public let redactedSummary: String

    public init(
        domain: WeaveBoundaryDomain,
        operation: String,
        errorType: String,
        errorDomain: String,
        errorCode: Int,
        redactedSummary: String
    ) {
        self.domain = domain
        self.operation = operation
        self.errorType = errorType
        self.errorDomain = errorDomain
        self.errorCode = errorCode
        self.redactedSummary = redactedSummary
    }
}

/// Thread-safe, privacy-first boundary observability helper backed by `os.Logger` and `LogRedactor`.
/// Never records raw clipboard payloads, filenames, local paths, URL queries, or credentials.
public enum WeaveBoundaryDiagnostics {
    public typealias Observer = @Sendable (WeaveBoundaryDiagnosticEvent) -> Void

    /// Deterministic observation subscription handle. Cancels automatically on `deinit`.
    public final class ObserverToken: @unchecked Sendable {
        private let id: UUID
        private let cancelled = OSAllocatedUnfairLock(initialState: false)

        fileprivate init(id: UUID) {
            self.id = id
        }

        public func cancel() {
            let shouldRemove = cancelled.withLock { state -> Bool in
                if state { return false }
                state = true
                return true
            }
            if shouldRemove {
                WeaveBoundaryDiagnostics.removeObserver(id: id)
            }
        }

        deinit {
            cancel()
        }
    }

    private static let subsystem = "com.willxue.pw.weavepivot"
    private static let observers = OSAllocatedUnfairLock(initialState: [UUID: Observer]())
    private static let loggers: [WeaveBoundaryDomain: Logger] = Dictionary(
        uniqueKeysWithValues: WeaveBoundaryDomain.allCases.map {
            ($0, Logger(subsystem: subsystem, category: $0.loggerCategory))
        }
    )

    /// Installs a thread-safe diagnostic event observer for tests; call `token.cancel()` in `defer`.
    public static func addObserver(_ observer: @escaping Observer) -> ObserverToken {
        let id = UUID()
        observers.withLock { map in
            map[id] = observer
        }
        return ObserverToken(id: id)
    }

    private static func removeObserver(id: UUID) {
        _ = observers.withLock { map in
            map.removeValue(forKey: id)
        }
    }

    /// Returns `true` when an error is benign (task cancellation or, when `suppressNotFound == true`, an expected file/cache miss).
    public static func shouldSuppress(_ error: any Error, suppressNotFound: Bool) -> Bool {
        if isCancellation(error) {
            return true
        }
        if suppressNotFound && isNotFound(error) {
            return true
        }
        var current = (error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError
        var depth = 0
        while let underlying = current, depth < 4 {
            if isCancellation(underlying) {
                return true
            }
            if suppressNotFound && isNotFound(underlying) {
                return true
            }
            current = underlying.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return false
    }

    /// Produces a strictly redacted, length-bounded summary from `error.localizedDescription`.
    public static func sanitizeErrorSummary(_ error: any Error) -> String {
        let summary = LogRedactor.redactBoundarySummary(error.localizedDescription)
        if !summary.isEmpty {
            return summary
        }
        let nsError = error as NSError
        return "\(nsError.domain)#\(nsError.code)"
    }

    /// Records a boundary error unless suppressed by cancellation or `suppressNotFound`.
    @discardableResult
    public static func record(
        _ error: any Error,
        domain: WeaveBoundaryDomain,
        operation: String,
        suppressNotFound: Bool = false
    ) -> WeaveBoundaryDiagnosticEvent? {
        guard !shouldSuppress(error, suppressNotFound: suppressNotFound) else {
            return nil
        }
        let nsError = error as NSError
        let event = WeaveBoundaryDiagnosticEvent(
            domain: domain,
            operation: operation,
            errorType: String(reflecting: type(of: error)),
            errorDomain: nsError.domain,
            errorCode: nsError.code,
            redactedSummary: sanitizeErrorSummary(error)
        )

        if let logger = loggers[domain] {
            logger.warning(
                "boundary_failure domain=\(event.domain.rawValue, privacy: .public) op=\(event.operation, privacy: .public) type=\(event.errorType, privacy: .public) errDomain=\(event.errorDomain, privacy: .public) code=\(event.errorCode, privacy: .public) summary=\(event.redactedSummary, privacy: .private)"
            )
        }

        let snapshot = observers.withLock { Array($0.values) }
        for observer in snapshot {
            observer(event)
        }
        return event
    }

    /// Runs a synchronous throwing boundary operation, returning `nil` and recording diagnostics on non-benign failure.
    @discardableResult
    public static func run<T>(
        domain: WeaveBoundaryDomain,
        operation: String,
        suppressNotFound: Bool = false,
        _ body: () throws -> T
    ) -> T? {
        do {
            return try body()
        } catch {
            _ = record(error, domain: domain, operation: operation, suppressNotFound: suppressNotFound)
            return nil
        }
    }

    /// Runs a synchronous throwing boundary operation returning an optional value, recording diagnostics on non-benign failure.
    public static func runOptional<T>(
        domain: WeaveBoundaryDomain,
        operation: String,
        suppressNotFound: Bool = false,
        _ body: () throws -> T?
    ) -> T? {
        do {
            return try body()
        } catch {
            _ = record(error, domain: domain, operation: operation, suppressNotFound: suppressNotFound)
            return nil
        }
    }

    /// Runs an asynchronous throwing boundary operation while inheriting the caller's actor isolation.
    @discardableResult
    public static func runAsync<T>(
        domain: WeaveBoundaryDomain,
        operation: String,
        suppressNotFound: Bool = false,
        isolation: isolated (any Actor)? = #isolation,
        _ body: () async throws -> T
    ) async -> T? {
        _ = isolation
        do {
            return try await body()
        } catch {
            _ = record(error, domain: domain, operation: operation, suppressNotFound: suppressNotFound)
            return nil
        }
    }

    /// Runs an asynchronous throwing optional-returning boundary operation while inheriting the caller's actor isolation.
    public static func runAsyncOptional<T>(
        domain: WeaveBoundaryDomain,
        operation: String,
        suppressNotFound: Bool = false,
        isolation: isolated (any Actor)? = #isolation,
        _ body: () async throws -> T?
    ) async -> T? {
        _ = isolation
        do {
            return try await body()
        } catch {
            _ = record(error, domain: domain, operation: operation, suppressNotFound: suppressNotFound)
            return nil
        }
    }

    private static func isCancellation(_ error: any Error) -> Bool {
        if error is CancellationError {
            return true
        }
        if let urlError = error as? URLError, urlError.code == .cancelled {
            return true
        }
        if let cocoaError = error as? CocoaError, cocoaError.code == .userCancelled {
            return true
        }
        if String(reflecting: type(of: error)) == "Swift.CancellationError" {
            return true
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return true
        }
        if nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError {
            return true
        }
        if nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(ECANCELED) {
            return true
        }
        return false
    }

    private static func isNotFound(_ error: any Error) -> Bool {
        if let atomicError = error as? POSIXAtomicFileStoreError {
            switch atomicError {
            case .fileNotFound:
                return true
            case .posix(let code):
                return code == ENOENT
            case .symlinkOrNonRegularFile, .directoryOwnershipMismatch, .fileTooLarge:
                return false
            }
        }
        if let blobError = error as? ManagedBlobStoreError {
            switch blobError {
            case .missingBlob:
                return true
            case .posix(let code):
                return code == ENOENT
            case .invalidRoot, .notOwned, .unsafeFile, .sizeLimitExceeded, .corruptBlob:
                return false
            }
        }
        if let cocoaError = error as? CocoaError {
            if cocoaError.code == .fileReadNoSuchFile || cocoaError.code == .fileNoSuchFile {
                return true
            }
        }
        if let posixError = error as? POSIXError, posixError.code == .ENOENT {
            return true
        }
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain && (nsError.code == 260 || nsError.code == 4) {
            return true
        }
        if nsError.domain == NSPOSIXErrorDomain && nsError.code == Int(ENOENT) {
            return true
        }
        return false
    }
}
