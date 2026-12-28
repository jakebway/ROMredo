import Foundation
import Python

struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Runs the bundled Python patch engine. All calls happen on one serial queue.
enum PythonEngine {
    private static let queue = DispatchQueue(label: "romredo.python", qos: .userInitiated)
    private static var started = false

    static func call(_ request: [String: Any]) async throws -> [String: Any] {
        let body = String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self)
        let reply: String = try await withCheckedThrowingContinuation { done in
            queue.async { done.resume(with: Result { try run(body) }) }
        }
        guard let object = try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any] else {
            throw Failure("The patch engine sent an unreadable reply.")
        }
        if object["ok"] as? Bool != true {
            throw Failure(object["error"] as? String ?? "The patch engine failed.")
        }
        return object
    }

    private static func start() throws {
        if started { return }
        guard let root = Bundle.main.resourcePath else { throw Failure("No app resources.") }
        setenv("PYTHONHOME", root + "/python", 1)
        setenv("PYTHONPATH", root + "/python_app:" + root + "/app_packages", 1)
        setenv("PYTHONDONTWRITEBYTECODE", "1", 1)
        setenv("PYTHONUTF8", "1", 1)
        setenv("TMPDIR", NSTemporaryDirectory(), 1)
        Py_Initialize()
        guard Py_IsInitialized() != 0 else { throw Failure("Python did not start.") }
        _ = PyEval_SaveThread()
        started = true
    }

    private static func run(_ request: String) throws -> String {
        try start()
        let gil = PyGILState_Ensure()
        defer { PyGILState_Release(gil) }
        func fail() -> Failure {
            PyErr_Print()
            return Failure("The patch engine could not run.")
        }
        guard let module = PyImport_ImportModule("romredo.engine") else { throw fail() }
        defer { Py_DecRef(module) }
        guard let function = PyObject_GetAttrString(module, "handle") else { throw fail() }
        defer { Py_DecRef(function) }
        guard let arguments = PyTuple_New(1) else { throw fail() }
        defer { Py_DecRef(arguments) }
        // PyTuple_SetItem takes over the reference to the string
        guard let text = PyUnicode_FromString(request), PyTuple_SetItem(arguments, 0, text) == 0 else { throw fail() }
        guard let result = PyObject_CallObject(function, arguments) else { throw fail() }
        defer { Py_DecRef(result) }
        guard let utf8 = PyUnicode_AsUTF8(result) else { throw fail() }
        return String(cString: utf8)
    }
}
