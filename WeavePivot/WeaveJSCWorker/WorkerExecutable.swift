import Foundation
import JavaScriptCore

/// Standalone JavaScriptCore host. The application launches this executable as a child process so
/// the host can terminate a script that never returns from a synchronous JavaScript call.
enum JSCWorkerExecutable {
    static let commandLineFlag = "--weave-jsc-worker"

    static func runIfRequested(arguments: [String] = CommandLine.arguments) -> Bool {
        guard arguments.contains(commandLineFlag) else { return false }
        run()
        return true
    }

    static func run() {
        let session = WorkerSession()
        while let line = readLine() {
            guard let data = line.data(using: .utf8),
                  let request = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let requestID = request["id"] as? String,
                  let command = request["command"] as? String else {
                continue
            }

            do {
                let result = try session.perform(command: command, request: request)
                writeMessage(["id": requestID, "success": true, "resultJSON": result as Any? ?? NSNull()])
                if command == "stop" { return }
            } catch {
                writeMessage(["id": requestID, "success": false, "error": error.workerErrorMessage])
            }
        }
    }

    private static let outputLock = NSLock()

    fileprivate static func writeMessage(_ value: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]),
              var line = String(data: data, encoding: .utf8) else { return }
        line.append("\n")
        outputLock.withLock {
            FileHandle.standardOutput.write(Data(line.utf8))
        }
    }
}

private final class WorkerSession {
    private var context: JSContext?
    private var pluginID = ""
    private var defaultIconName = "plugins"
    private var settings: [String: Any] = [:]
    private var lastException: String?

    func perform(command: String, request: [String: Any]) throws -> String? {
        switch command {
        case "activate":
            try activate(request)
            return nil
        case "deactivate":
            try callVoid(method: "deactivate")
            context = nil
            return nil
        case "callJSON":
            guard let method = request["method"] as? String else {
                throw WorkerError.invalidRequest
            }
            let arguments = try decodeArguments(request["argumentsJSON"] as? String)
            return try callJSON(method: method, arguments: arguments)
        case "callVoid":
            guard let method = request["method"] as? String else {
                throw WorkerError.invalidRequest
            }
            let arguments = try decodeArguments(request["argumentsJSON"] as? String)
            try callVoid(method: method, arguments: arguments)
            return nil
        case "settingChanged":
            guard let key = request["key"] as? String else {
                throw WorkerError.invalidRequest
            }
            let value = try decodeJSON(request["valueJSON"] as? String)
            if let value {
                settings[key] = value
            } else {
                settings.removeValue(forKey: key)
            }
            if let context,
               let entry = context.objectForKeyedSubscript("__weavePlugin"),
               let callback = entry.objectForKeyedSubscript("onSettingChanged"),
               !callback.isUndefined {
                lastException = nil
                _ = callback.call(withArguments: [key, value ?? NSNull()])
                try throwLastExceptionIfNeeded()
            }
            return nil
        case "stop":
            try callVoid(method: "deactivate")
            context = nil
            return nil
        default:
            throw WorkerError.invalidRequest
        }
    }

    private func activate(_ request: [String: Any]) throws {
        guard let pluginID = request["pluginID"] as? String,
              let source = request["source"] as? String,
              let capabilities = request["capabilities"] as? [String] else {
            throw WorkerError.invalidRequest
        }
        self.pluginID = pluginID
        let icon = (request["defaultIconName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        defaultIconName = icon.flatMap { $0.isEmpty ? nil : $0 } ?? "plugins"
        settings = try decodeJSONDictionary(request["settingsJSON"] as? String)

        guard let context = JSContext() else {
            throw WorkerError.contextUnavailable
        }
        context.exceptionHandler = { [weak self] _, exception in
            self?.lastException = exception?.toString() ?? "Unknown JavaScript error"
        }
        self.context = context
        installWeaveBridge(in: context, capabilities: capabilities)

        let bootstrap = """
        var __weaveModule = { exports: {} };
        var __weaveExports = __weaveModule.exports;
        globalThis.__weavePlugin = (function(module, exports, weave) {
        \(source)
        return (typeof WeavePluginEntry !== 'undefined') ? WeavePluginEntry : (module.exports.default || module.exports);
        })(__weaveModule, __weaveExports, weave);
        """
        lastException = nil
        _ = context.evaluateScript(bootstrap)
        try throwLastExceptionIfNeeded()

        if let entry = context.objectForKeyedSubscript("__weavePlugin"),
           let activate = entry.objectForKeyedSubscript("activate"),
           !activate.isUndefined {
            lastException = nil
            _ = activate.call(withArguments: [])
            try throwLastExceptionIfNeeded()
        }
    }

    private func installWeaveBridge(in context: JSContext, capabilities: [String]) {
        let weave = JSValue(newObjectIn: context)
        weave?.setObject(pluginID, forKeyedSubscript: "pluginID" as NSString)
        weave?.setObject(capabilities, forKeyedSubscript: "capabilities" as NSString)

        let log: @convention(block) (String, String) -> Void = { level, message in
            JSCWorkerExecutable.writeMessage(["event": "log", "level": level, "message": message])
        }
        weave?.setObject(log, forKeyedSubscript: "log" as NSString)

        let toast: @convention(block) (String, String) -> Void = { message, tone in
            JSCWorkerExecutable.writeMessage(["event": "toast", "message": message, "tone": tone])
        }
        weave?.setObject(toast, forKeyedSubscript: "toast" as NSString)

        let fallbackIcon = defaultIconName
        let submitWing: @convention(block) (String, String, Int, String, String) -> Void = { id, side, priority, label, symbol in
            JSCWorkerExecutable.writeMessage([
                "event": "submitWing",
                "id": id,
                "side": side,
                "priority": priority,
                "label": label,
                "symbol": symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? fallbackIcon : symbol
            ])
        }
        weave?.setObject(submitWing, forKeyedSubscript: "submitWing" as NSString)

        let withdrawWings: @convention(block) () -> Void = {
            JSCWorkerExecutable.writeMessage(["event": "withdrawWings"])
        }
        weave?.setObject(withdrawWings, forKeyedSubscript: "withdrawWings" as NSString)

        let settingGet: @convention(block) (String) -> Any? = { [weak self] key in
            self?.settings[key]
        }
        weave?.setObject(settingGet, forKeyedSubscript: "settingGet" as NSString)

        let settingSet: @convention(block) (String, JSValue) -> Void = { [weak self] key, rawValue in
            guard let value = rawValue.toObject(), JSONSerialization.isValidJSONObject(["value": value]),
                  let valueData = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]),
                  let valueJSON = String(data: valueData, encoding: .utf8) else { return }
            self?.settings[key] = value
            JSCWorkerExecutable.writeMessage(["event": "settingSet", "key": key, "valueJSON": valueJSON])
        }
        weave?.setObject(settingSet, forKeyedSubscript: "settingSet" as NSString)

        let storageWrite: @convention(block) (String, String) -> Void = { path, text in
            JSCWorkerExecutable.writeMessage(["event": "storageWrite", "path": path, "text": text])
        }
        weave?.setObject(storageWrite, forKeyedSubscript: "storageWrite" as NSString)

        context.setObject(weave, forKeyedSubscript: "weave" as NSString)
    }

    private func callJSON(method: String, arguments: [Any]) throws -> String? {
        guard let context else { throw WorkerError.pluginInactive }
        guard let entry = context.objectForKeyedSubscript("__weavePlugin"),
              let function = entry.objectForKeyedSubscript(method),
              !function.isUndefined else { return nil }
        lastException = nil
        let result = function.call(withArguments: arguments)
        try throwLastExceptionIfNeeded()
        guard let result, !result.isUndefined, !result.isNull,
              let stringify = context.objectForKeyedSubscript("JSON")?.objectForKeyedSubscript("stringify"),
              let json = stringify.call(withArguments: [result]),
              !json.isUndefined,
              let jsonString = json.toString() else {
            return nil
        }
        return jsonString
    }

    private func callVoid(method: String, arguments: [Any] = []) throws {
        guard let context else { throw WorkerError.pluginInactive }
        guard let entry = context.objectForKeyedSubscript("__weavePlugin"),
              let function = entry.objectForKeyedSubscript(method),
              !function.isUndefined else { return }
        lastException = nil
        _ = function.call(withArguments: arguments)
        try throwLastExceptionIfNeeded()
    }

    private func throwLastExceptionIfNeeded() throws {
        if let lastException {
            self.lastException = nil
            throw WorkerError.scriptFailed(lastException)
        }
    }

    private func decodeArguments(_ json: String?) throws -> [Any] {
        guard let json else { return [] }
        guard let value = try JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed]) as? [Any] else {
            throw WorkerError.invalidRequest
        }
        return value
    }

    private func decodeJSON(_ json: String?) throws -> Any? {
        guard let json else { return nil }
        return try JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed])
    }

    private func decodeJSONDictionary(_ json: String?) throws -> [String: Any] {
        guard let json else { return [:] }
        guard let value = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else {
            throw WorkerError.invalidRequest
        }
        return value
    }
}

private enum WorkerError: Error {
    case contextUnavailable
    case invalidRequest
    case pluginInactive
    case scriptFailed(String)

    var message: String {
        switch self {
        case .contextUnavailable: "JavaScriptCore context is unavailable"
        case .invalidRequest: "Invalid worker request"
        case .pluginInactive: "Plugin worker is inactive"
        case .scriptFailed(let message): message
        }
    }
}

private extension Error {
    var workerErrorMessage: String {
        (self as? WorkerError)?.message ?? String(describing: self)
    }
}
