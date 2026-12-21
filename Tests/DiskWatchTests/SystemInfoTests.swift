import Testing
@testable import DiskWatch

@Test func freeSpaceIsPlausible() throws {
    let free = try SystemInfo.freeBytes()
    #expect(free > 0 && free < 100_000_000_000_000)
}

@Test func swapIsNotNegative() { #expect(SystemInfo.swapBytes() >= 0) }

@Test func processPathsIncludeThisProcess() {
    #expect(SystemInfo.processPaths().contains { $0.contains("swiftpm") || $0.contains("xctest") })
}

private let toolCases: [(String, Set<String>)] = [
    ("/Applications/Claude.app/Contents/MacOS/Claude", ["Claude"]),
    ("/Users/x/.vscode/extensions/anthropic.claude-code/resources/native-binary/claude", ["Claude"]),
    ("/Users/x/.local/share/claude/versions/2.1.330", ["Claude"]),
    ("/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex", ["ChatGPT", "Codex"]),
    ("/Applications/Visual Studio Code.app/Contents/MacOS/Electron", ["VS Code"]),
    ("/Applications/Cursor.app/Contents/MacOS/Cursor", ["Cursor"]),
    ("/opt/homebrew/bin/ollama", ["Ollama"]),
    ("/opt/homebrew/bin/limactl", ["Docker/Colima"]),
    ("/Applications/Xcode.app/Contents/MacOS/Xcode", ["Xcode"]),
    ("/Applications/Xcode.app/Contents/Developer/usr/bin/git", []),
    ("/Library/Developer/PrivateFrameworks/CoreSimulator.framework/launchd_sim", ["iOS Simulator"]),
    ("/System/Library/X.framework/XPCServices/CursorUIViewService.xpc/Contents/MacOS/CursorUIViewService", []),
    ("/Applications/CodeMeter.app/Contents/MacOS/CodeMeter", []),
]

@Test(arguments: toolCases)
func recognisesTools(path: String, expected: Set<String>) {
    #expect(SystemInfo.tools(in: [path]) == expected)
}
