// excalidrawrender - Swift CLI
// Renders .excalidraw files to PNG using WKWebView (headless WebKit)
// Usage: excalidrawrender --in-path drawing.excalidraw --out-path output.png --scale 2.0 --transparent-background --dark-mode
//    or: excalidrawrender --json '{"inPath":"drawing.excalidraw","outPath":"output.png","scale":2,"transparentBackground":true,"darkMode":true}'
//
// Build: swiftc excalidrawrender.swift -o excalidrawrender -framework WebKit -framework AppKit

import Foundation
import AppKit
import WebKit

// MARK: - Args

struct Args {
    let inPath: String
    let outPath: String
    let scale: Double
    let transparentBackground: Bool
    let darkMode: Bool

    private struct JSONArgs: Decodable {
        let inPath: String
        let outPath: String
        let scale: Double?
        let transparentBackground: Bool?
        let darkMode: Bool?
    }

    static func parse() -> Args {
        let args = CommandLine.arguments
        var inPath: String?
        var outPath: String?
        var scale: Double = 2.0
        var transparentBackground = false
        var darkMode = false
        var jsonPayload: String?

        var i = 1
        while i < args.count {
            switch args[i] {
            case "--in-path":
                i += 1
                if i < args.count { inPath = args[i] }
            case "--out-path":
                i += 1
                if i < args.count { outPath = args[i] }
            case "--scale":
                i += 1
                if i < args.count { scale = Double(args[i]) ?? 2.0 }
            case "--transparent-background":
                transparentBackground = true
            case "--dark-mode":
                darkMode = true
            case "--json":
                i += 1
                if i < args.count { jsonPayload = args[i] }
            case "--help", "-h":
                fputs("usage: excalidrawrender --in-path <file.excalidraw> --out-path <out.png> [--scale 2.0] [--transparent-background] [--dark-mode]\n", stderr)
                fputs("   or: excalidrawrender --json '{\"inPath\":\"file.excalidraw\",\"outPath\":\"out.png\",\"scale\":2,\"transparentBackground\":true,\"darkMode\":false}'\n", stderr)
                exit(0)
            default:
                break
            }
            i += 1
        }

        if let jsonPayload {
            guard let data = jsonPayload.data(using: .utf8) else {
                fputs("Failed to decode --json payload as UTF-8.\n", stderr)
                exit(1)
            }

            do {
                let decoded = try JSONDecoder().decode(JSONArgs.self, from: data)
                return Args(
                    inPath: decoded.inPath,
                    outPath: decoded.outPath,
                    scale: decoded.scale ?? scale,
                    transparentBackground: decoded.transparentBackground ?? transparentBackground,
                    darkMode: decoded.darkMode ?? darkMode
                )
            } catch {
                fputs("Failed to parse --json payload: \(error)\n", stderr)
                exit(1)
            }
        }

        guard let inp = inPath, let outp = outPath else {
            fputs("usage: excalidrawrender --in-path <file.excalidraw> --out-path <out.png> [--scale 2.0] [--transparent-background] [--dark-mode]\n", stderr)
            fputs("   or: excalidrawrender --json '{\"inPath\":\"file.excalidraw\",\"outPath\":\"out.png\",\"scale\":2,\"transparentBackground\":true,\"darkMode\":false}'\n", stderr)
            exit(1)
        }

        return Args(
            inPath: inp,
            outPath: outp,
            scale: scale,
            transparentBackground: transparentBackground,
            darkMode: darkMode
        )
    }
}

// MARK: - Bundle resolution

func resolveBundlePath() -> String {
    let binaryDir = URL(fileURLWithPath: CommandLine.arguments[0])
        .resolvingSymlinksInPath()
        .deletingLastPathComponent()
        .path
    let sibling = (binaryDir as NSString).appendingPathComponent("excalidrawrender-bundle.js")
    if FileManager.default.fileExists(atPath: sibling) { return sibling }

    let share = "/usr/local/share/excalidrawrender/bundle.js"
    if FileManager.default.fileExists(atPath: share) { return share }

    fputs("excalidrawrender-bundle.js not found.\n", stderr)
    fputs("Place it alongside the binary or at /usr/local/share/excalidrawrender/bundle.js\n", stderr)
    fputs("Build it with: make bundle\n", stderr)
    exit(1)
}

// MARK: - Renderer

final class Renderer: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    private let webView: WKWebView
    private let outPath: String
    private let scale: Double
    private let transparentBackground: Bool
    private let darkMode: Bool
    private let sema = DispatchSemaphore(value: 0)
    private var finished = false
    var exitCode: Int32 = 0

    init(outPath: String, scale: Double, transparentBackground: Bool, darkMode: Bool) {
        self.outPath = outPath
        self.scale = scale
        self.transparentBackground = transparentBackground
        self.darkMode = darkMode

        let config = WKWebViewConfiguration()
        let tempHandler = TemporaryHandler()
        config.userContentController.add(tempHandler, name: "excalidrawrender")

        self.webView = WKWebView(
            frame: NSRect(x: 0, y: 0, width: 1, height: 1),
            configuration: config
        )

        super.init()

        webView.configuration.userContentController.removeScriptMessageHandler(forName: "excalidrawrender")
        webView.configuration.userContentController.add(self, name: "excalidrawrender")
        webView.navigationDelegate = self
    }

    func run(jsonString: String, bundlePath: String) {
        let escaped = jsonString
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "$", with: "\\$")

        let bundleData: Data
        do {
            bundleData = try Data(contentsOf: URL(fileURLWithPath: bundlePath))
        } catch {
            fputs("Failed to read bundle: \(error)\n", stderr)
            exitCode = 1
            sema.signal()
            return
        }

        let bundleBase64 = bundleData.base64EncodedString()
        let canvasBackgroundColor = transparentBackground ? "transparent" : (darkMode ? "#1e1e1e" : "#ffffff")
        let themeValue = darkMode ? "\"dark\"" : "\"light\""
        let exportBackgroundValue = transparentBackground ? "false" : "true"
        let exportWithDarkModeValue = darkMode ? "true" : "false"

        let html = """
        <!DOCTYPE html>
        <html>
        <head><meta charset="utf-8"></head>
        <body>
        <script>
        window.onerror = (message, source, lineno, colno, error) => {
          window.webkit.messageHandlers.excalidrawrender.postMessage({
            error: `window.onerror: ${String(message)} @ ${String(source)}:${String(lineno)}:${String(colno)} ${String(error?.stack || error?.message || "")}`
          });
          return true;
        };
        window.addEventListener("unhandledrejection", (event) => {
          window.webkit.messageHandlers.excalidrawrender.postMessage({
            error: `unhandledrejection: ${String(event.reason)}`
          });
        });
        </script>
        <script>
        (async () => {
          try {
            const bundleSource = atob(`\(bundleBase64)`);
            const moduleUrl = URL.createObjectURL(new Blob([bundleSource], { type: "text/javascript" }));
            const mod = await import(moduleUrl);
            URL.revokeObjectURL(moduleUrl);
            window.webkit.messageHandlers.excalidrawrender.postMessage({ status: "bundle-loaded" });
            const raw = `\(escaped)`;
            const data = JSON.parse(raw);
            window.webkit.messageHandlers.excalidrawrender.postMessage({ status: "export-started" });
            const exportToBlob = mod.exportToBlob;
            if (!exportToBlob) {
              throw new Error("exportToBlob is unavailable from the bundle module");
            }
            const blob = await exportToBlob({
              elements: data.elements ?? [],
              appState: {
                ...(data.appState ?? {}),
                theme: \(themeValue),
                exportBackground: \(exportBackgroundValue),
                exportWithDarkMode: \(exportWithDarkModeValue),
                viewBackgroundColor: "\(canvasBackgroundColor)",
              },
              files: data.files ?? {},
              getDimensions: (w, h) => ({
                width: Math.round(w * \(scale)),
                height: Math.round(h * \(scale)),
                scale: \(scale),
              }),
              mimeType: "image/png",
            });
            const reader = new FileReader();
            reader.onload = () => {
              const b64 = reader.result.split(",")[1];
              window.webkit.messageHandlers.excalidrawrender.postMessage({ ok: true, data: b64 });
            };
            reader.onerror = () => {
              window.webkit.messageHandlers.excalidrawrender.postMessage({ ok: false, error: "FileReader failed" });
            };
            reader.readAsDataURL(blob);
          } catch (e) {
            window.webkit.messageHandlers.excalidrawrender.postMessage({ ok: false, error: String(e) });
          }
        })();
        </script>
        </body>
        </html>
        """

        DispatchQueue.main.async {
            self.webView.loadHTMLString(html, baseURL: nil)
        }

        sema.wait()
    }

    private func finish(_ code: Int32) {
        guard !finished else { return }
        finished = true
        exitCode = code
        sema.signal()
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fputs("WebKit navigation error: \(error.localizedDescription)\n", stderr)
        finish(1)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fputs("WebKit provisional navigation error: \(error.localizedDescription)\n", stderr)
        finish(1)
    }

    // MARK: WKScriptMessageHandler

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any] else {
            fputs("Unexpected message from WebKit\n", stderr)
            finish(1)
            return
        }

        if let status = body["status"] as? String {
            fputs("WebKit status: \(status)\n", stderr)
            return
        }

        if let errMsg = body["error"] as? String {
            fputs("Render error: \(errMsg)\n", stderr)
            finish(1)
            return
        }

        guard let b64 = body["data"] as? String,
              let pngData = Data(base64Encoded: b64) else {
            fputs("No image data in message\n", stderr)
            finish(1)
            return
        }

        do {
            try pngData.write(to: URL(fileURLWithPath: outPath))
            finish(0)
        } catch {
            fputs("Failed to write PNG to \(outPath): \(error)\n", stderr)
            finish(1)
        }
    }
}

private final class TemporaryHandler: NSObject, WKScriptMessageHandler {
    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage) {}
}

// MARK: - Entry point

let args = Args.parse()

guard FileManager.default.fileExists(atPath: args.inPath) else {
    fputs("Input file not found: \(args.inPath)\n", stderr)
    exit(1)
}

guard let jsonData = FileManager.default.contents(atPath: args.inPath),
      let jsonString = String(data: jsonData, encoding: .utf8) else {
    fputs("Failed to read input file: \(args.inPath)\n", stderr)
    exit(1)
}

let bundlePath = resolveBundlePath()

let outURL = URL(fileURLWithPath: args.outPath)
let outDir = outURL.deletingLastPathComponent().path
if !outDir.isEmpty && outDir != "/" {
    try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true, attributes: nil)
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

let renderer = Renderer(
    outPath: args.outPath,
    scale: args.scale,
    transparentBackground: args.transparentBackground,
    darkMode: args.darkMode
)

DispatchQueue.global().async {
    renderer.run(jsonString: jsonString, bundlePath: bundlePath)
    DispatchQueue.main.async {
        exit(renderer.exitCode)
    }
}

app.run()
