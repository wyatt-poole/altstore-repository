import Foundation
import JavaScriptCore
import UIKit

// Escape hatch for things the block format can't express: the server can
// ship small JavaScript functions and run them with a "script" hook.
// One JSContext for the app's life. Errors are caught and logged, never thrown.
@MainActor
final class ScriptEngine {
    private weak var store: ScreenStore?
    private let context: JSContext
    private var sources: [String: String] = [:]

    init(store: ScreenStore) {
        self.store = store
        context = JSContext()!
        context.name = "Planner"

        context.exceptionHandler = { [weak store] _, exception in
            let message = exception?.toString() ?? "unknown script error"
            MainActor.assumeIsolated {
                store?.note(error: "script: \(message)")
            }
        }

        installNative()
    }

    /// Adds or replaces scripts by name ({"name": "js source"}).
    func add(_ scripts: [String: JSON]) {
        for (name, value) in scripts {
            if let source = value.string { sources[name] = source }
        }
    }

    /// Updates the read-only native.screen object.
    func setScreen(_ screen: JSON) {
        _ = context.objectForKeyedSubscript("__setScreen")?.call(withArguments: [screen.text])
    }

    /// Runs scripts[name] with `args` defined.
    func run(name: String, args: JSON?) {
        guard let source = sources[name] else {
            store?.note(error: "script \(name) not found")
            return
        }
        // Wrap in a function so `args` is a local and `return` works.
        let wrapped = "(function (args) {\n\(source)\n})"
        guard let function = context.evaluateScript(wrapped), !function.isUndefined else { return }
        _ = function.call(withArguments: [(args ?? .object([:])).any])
        store?.log("ran script \(name)")
    }

    // MARK: The `native` object

    private func installNative() {
        guard let native = JSValue(newObjectIn: context) else { return }

        let haptic: @convention(block) (JSValue?) -> Void = { style in
            MainActor.assumeIsolated { Haptics.play(style?.toString()) }
        }
        let toast: @convention(block) (JSValue?) -> Void = { [weak self] text in
            MainActor.assumeIsolated { self?.store?.showToast(text?.toString() ?? "") }
        }
        let openURL: @convention(block) (JSValue?) -> Void = { text in
            MainActor.assumeIsolated {
                if let text = text?.toString(), let url = URL(string: text) {
                    UIApplication.shared.open(url)
                }
            }
        }
        let clipboard: @convention(block) (JSValue?) -> Void = { text in
            MainActor.assumeIsolated { UIPasteboard.general.string = text?.toString() ?? "" }
        }
        let action: @convention(block) (JSValue?, JSValue?) -> Void = { [weak self] op, args in
            MainActor.assumeIsolated {
                guard let store = self?.store, let op = op?.toString() else { return }
                let body = JSON(any: args?.isUndefined == false ? args?.toObject() : nil)
                Task { await store.send(op: op, args: body.object == nil ? .object([:]) : body) }
            }
        }
        let sheet: @convention(block) (JSValue?, JSValue?) -> Void = { [weak self] name, args in
            MainActor.assumeIsolated {
                guard let name = name?.toString() else { return }
                let body = JSON(any: args?.isUndefined == false ? args?.toObject() : nil)
                self?.store?.openSheet(name: name, args: body)
            }
        }
        let log: @convention(block) (JSValue?) -> Void = { [weak self] text in
            MainActor.assumeIsolated { self?.store?.log("js: \(text?.toString() ?? "")") }
        }

        native.setObject(haptic, forKeyedSubscript: "haptic" as NSString)
        native.setObject(toast, forKeyedSubscript: "toast" as NSString)
        native.setObject(openURL, forKeyedSubscript: "openURL" as NSString)
        native.setObject(clipboard, forKeyedSubscript: "clipboard" as NSString)
        native.setObject(action, forKeyedSubscript: "action" as NSString)
        native.setObject(sheet, forKeyedSubscript: "sheet" as NSString)
        native.setObject(log, forKeyedSubscript: "log" as NSString)
        context.setObject(native, forKeyedSubscript: "native" as NSString)

        // native.screen is a frozen copy, replaced on every refresh.
        _ = context.evaluateScript("""
        function __freeze(o) {
          if (o && typeof o === 'object') { Object.values(o).forEach(__freeze); Object.freeze(o); }
          return o;
        }
        function __setScreen(text) {
          Object.defineProperty(native, 'screen', {
            value: __freeze(JSON.parse(text)), writable: false, configurable: true, enumerable: true
          });
        }
        __setScreen('null');
        """)
    }
}
