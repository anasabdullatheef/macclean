import Foundation

// MARK: - ANSI Colors

enum Color: String {
    case red = "\u{1B}[31m"
    case green = "\u{1B}[32m"
    case yellow = "\u{1B}[33m"
    case blue = "\u{1B}[34m"
    case cyan = "\u{1B}[36m"
    case bold = "\u{1B}[1m"
    case dim = "\u{1B}[2m"
    case reset = "\u{1B}[0m"
}

func colored(_ text: String, _ color: Color) -> String {
    "\(color.rawValue)\(text)\(Color.reset.rawValue)"
}

// MARK: - Models

struct CleanItem {
    let name: String
    let detail: String
    let sizeBytes: UInt64
    let cleanAction: () -> Bool
}

// MARK: - Helpers

let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser.path

func formatBytes(_ bytes: UInt64) -> String {
    let units = ["B", "KB", "MB", "GB", "TB"]
    var value = Double(bytes)
    var unitIndex = 0
    while value >= 1024 && unitIndex < units.count - 1 {
        value /= 1024
        unitIndex += 1
    }
    if unitIndex == 0 { return "\(bytes) B" }
    return String(format: "%.1f %@", value, units[unitIndex])
}

func directorySize(at path: String) -> UInt64 {
    guard let enumerator = fm.enumerator(atPath: path) else { return 0 }
    var total: UInt64 = 0
    while let file = enumerator.nextObject() as? String {
        let fullPath = (path as NSString).appendingPathComponent(file)
        if let attrs = try? fm.attributesOfItem(atPath: fullPath),
           let size = attrs[.size] as? UInt64 {
            total += size
        }
    }
    return total
}

func getFreeSpace() -> UInt64 {
    let url = URL(fileURLWithPath: "/")
    if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
       let capacity = values.volumeAvailableCapacityForImportantUsage {
        return UInt64(capacity)
    }
    return 0
}

func removeDirectory(_ path: String) -> Bool {
    guard fm.fileExists(atPath: path) else { return true }
    do {
        try fm.removeItem(atPath: path)
        return true
    } catch {
        print(colored("  Error: \(error.localizedDescription)", .red))
        return false
    }
}

func removeDirectoryContents(_ path: String) -> Bool {
    guard fm.fileExists(atPath: path) else { return true }
    do {
        let items = try fm.contentsOfDirectory(atPath: path)
        for item in items {
            try fm.removeItem(atPath: (path as NSString).appendingPathComponent(item))
        }
        return true
    } catch {
        print(colored("  Error: \(error.localizedDescription)", .red))
        return false
    }
}

@discardableResult
func shell(_ command: String) -> (output: String, status: Int32) {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/bin/zsh")
    process.arguments = ["-c", command]
    process.standardOutput = pipe
    process.standardError = pipe
    do {
        try process.run()
        process.waitUntilExit()
    } catch {
        return ("", 1)
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    let output = String(data: data, encoding: .utf8) ?? ""
    return (output, process.terminationStatus)
}

// MARK: - Scanners

func scanDirectory(_ path: String, name: String, detail: String) -> CleanItem? {
    let fullPath = path.hasPrefix("~") ? path.replacingOccurrences(of: "~", with: home) : path
    guard fm.fileExists(atPath: fullPath) else { return nil }
    let size = directorySize(at: fullPath)
    guard size > 1_000_000 else { return nil } // Skip if < 1 MB
    return CleanItem(name: name, detail: detail, sizeBytes: size) {
        removeDirectoryContents(fullPath)
    }
}

func scanXcodeDerivedData() -> CleanItem? {
    scanDirectory(
        "\(home)/Library/Developer/Xcode/DerivedData",
        name: "Xcode Derived Data",
        detail: "Build caches, index data"
    )
}

func scanXcodeArchives() -> CleanItem? {
    scanDirectory(
        "\(home)/Library/Developer/Xcode/Archives",
        name: "Xcode Archives",
        detail: "Old app archives"
    )
}

func scanSimulatorDeviceCaches() -> CleanItem? {
    let path = "\(home)/Library/Developer/CoreSimulator/Caches"
    let path2 = "/Library/Developer/CoreSimulator/Caches"
    var totalSize: UInt64 = 0
    if fm.fileExists(atPath: path) { totalSize += directorySize(at: path) }
    if fm.fileExists(atPath: path2) { totalSize += directorySize(at: path2) }

    // Also check for unused simulator device data
    let devicesPath = "\(home)/Library/Developer/CoreSimulator/Devices"
    if fm.fileExists(atPath: devicesPath) { totalSize += directorySize(at: devicesPath) }

    guard totalSize > 1_000_000 else { return nil }
    return CleanItem(
        name: "Simulator Device Data",
        detail: "Cached simulator app data & devices",
        sizeBytes: totalSize
    ) {
        _ = shell("xcrun simctl delete unavailable 2>/dev/null")
        _ = removeDirectoryContents(path)
        return true
    }
}

struct SimRuntime {
    let name: String
    let uuid: String
    let sizeLabel: String
}

func scanOldSimulatorRuntimes() -> CleanItem? {
    let result = shell("xcrun simctl runtime list 2>/dev/null")
    guard result.status == 0 else { return nil }

    var runtimes: [SimRuntime] = []
    let lines = result.output.components(separatedBy: "\n")

    // Find tvOS, watchOS, xrOS runtimes and old iOS runtimes
    var currentPlatform = ""
    for line in lines {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("-- ") && trimmed.hasSuffix(" --") {
            currentPlatform = String(trimmed.dropFirst(3).dropLast(3))
            continue
        }

        // Parse runtime line like: iOS 18.0 (22A3351) - CC5F995A-... (Ready)
        if trimmed.contains(" - ") && trimmed.contains("(Ready)") {
            let parts = trimmed.components(separatedBy: " - ")
            guard parts.count >= 2 else { continue }
            let name = parts[0].trimmingCharacters(in: .whitespaces)
            let uuidPart = parts[1].trimmingCharacters(in: .whitespaces)
            let uuid = uuidPart.components(separatedBy: " ").first ?? ""

            let isNonIOS = currentPlatform.hasPrefix("tvOS") ||
                           currentPlatform.hasPrefix("watchOS") ||
                           currentPlatform.hasPrefix("xrOS")

            if isNonIOS {
                runtimes.append(SimRuntime(name: "\(currentPlatform): \(name)", uuid: uuid, sizeLabel: ""))
            }
        }
    }

    guard !runtimes.isEmpty else { return nil }

    // Estimate ~10-16 GB per runtime
    let estimatedSize = UInt64(runtimes.count) * 12 * 1024 * 1024 * 1024

    return CleanItem(
        name: "Unused Simulator Runtimes",
        detail: "\(runtimes.count) runtimes (tvOS/watchOS/xrOS)",
        sizeBytes: estimatedSize
    ) {
        var success = true
        for rt in runtimes {
            let res = shell("xcrun simctl runtime delete \(rt.uuid) 2>/dev/null")
            if res.status != 0 { success = false }
        }
        return success
    }
}

func scanYarnCache() -> CleanItem? {
    scanDirectory("\(home)/Library/Caches/Yarn", name: "Yarn Cache", detail: "Yarn package cache")
}

func scanHomebrewCache() -> CleanItem? {
    scanDirectory("\(home)/Library/Caches/Homebrew", name: "Homebrew Cache", detail: "Downloaded formulae & casks")
}

func scanCocoaPodsCache() -> CleanItem? {
    scanDirectory("\(home)/Library/Caches/CocoaPods", name: "CocoaPods Cache", detail: "Pod spec & download cache")
}

func scanPipCache() -> CleanItem? {
    scanDirectory("\(home)/Library/Caches/pip", name: "pip Cache", detail: "Python package cache")
}

func scanNpmCache() -> CleanItem? {
    scanDirectory("\(home)/.npm/_cacache", name: "npm Cache", detail: "npm package cache")
}

func scanPnpmStore() -> CleanItem? {
    let path = "\(home)/Library/pnpm/store"
    let path2 = "\(home)/.local/share/pnpm/store"
    var targetPath = path
    if !fm.fileExists(atPath: path) {
        if fm.fileExists(atPath: path2) {
            targetPath = path2
        } else {
            return nil
        }
    }
    let size = directorySize(at: targetPath)
    guard size > 1_000_000 else { return nil }
    return CleanItem(name: "pnpm Store", detail: "pnpm content-addressable store", sizeBytes: size) {
        let res = shell("pnpm store prune 2>/dev/null")
        return res.status == 0
    }
}

func scanGradleCache() -> CleanItem? {
    scanDirectory("\(home)/.gradle/caches", name: "Gradle Caches", detail: "Android/Java build caches")
}

func scanDartPubCache() -> CleanItem? {
    scanDirectory("\(home)/.pub-cache", name: "Dart/Flutter Pub Cache", detail: "Flutter package cache")
}

func scanDownloads() -> CleanItem? {
    let path = "\(home)/Downloads"
    guard fm.fileExists(atPath: path) else { return nil }
    let size = directorySize(at: path)
    guard size > 10_000_000 else { return nil } // Skip if < 10 MB
    return CleanItem(name: "Downloads Folder", detail: "~/Downloads contents", sizeBytes: size) {
        removeDirectoryContents(path)
    }
}

func scanAdobeCache() -> CleanItem? {
    scanDirectory("\(home)/Library/Caches/Adobe", name: "Adobe Cache", detail: "Adobe app caches")
}

func scanPlaywrightCache() -> CleanItem? {
    scanDirectory(
        "\(home)/Library/Caches/ms-playwright",
        name: "Playwright Browsers",
        detail: "Playwright test browser binaries"
    )
}

func scanGeneralCaches() -> CleanItem? {
    // Scan ~/Library/Caches for other large items not covered above
    let cachesPath = "\(home)/Library/Caches"
    guard fm.fileExists(atPath: cachesPath) else { return nil }

    let knownCaches = Set([
        "Yarn", "Homebrew", "CocoaPods", "pip", "Adobe", "ms-playwright",
        "Google", "com.apple" // Skip Google per user preference, skip Apple system caches
    ])

    var totalSize: UInt64 = 0
    var dirs: [String] = []
    if let items = try? fm.contentsOfDirectory(atPath: cachesPath) {
        for item in items {
            let skip = knownCaches.contains(where: { item.hasPrefix($0) })
            if skip { continue }
            let fullPath = (cachesPath as NSString).appendingPathComponent(item)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: fullPath, isDirectory: &isDir), isDir.boolValue {
                let size = directorySize(at: fullPath)
                if size > 50_000_000 { // Only count dirs > 50 MB
                    totalSize += size
                    dirs.append(item)
                }
            }
        }
    }

    guard totalSize > 1_000_000 else { return nil }
    return CleanItem(
        name: "Other App Caches",
        detail: "\(dirs.count) app caches (excl. Google & Apple)",
        sizeBytes: totalSize
    ) {
        var success = true
        for dir in dirs {
            let fullPath = (cachesPath as NSString).appendingPathComponent(dir)
            if !removeDirectory(fullPath) { success = false }
        }
        return success
    }
}

func scanTimeMachineSnapshots() -> CleanItem? {
    let result = shell("tmutil listlocalsnapshots / 2>/dev/null")
    guard result.status == 0 else { return nil }
    let snapshots = result.output.components(separatedBy: "\n")
        .filter { $0.contains("com.apple") }
    guard !snapshots.isEmpty else { return nil }

    // Local snapshots can be very large but we can't easily measure them
    // Estimate conservatively
    return CleanItem(
        name: "Time Machine Snapshots",
        detail: "\(snapshots.count) local snapshot(s)",
        sizeBytes: UInt64(snapshots.count) * 2 * 1024 * 1024 * 1024 // ~2GB estimate each
    ) {
        let res = shell("tmutil thinlocalsnapshots / 9999999999 4 2>/dev/null")
        return res.status == 0
    }
}

func scanAndroidSDK() -> CleanItem? {
    let sdkPath = "\(home)/Library/Android/sdk"
    guard fm.fileExists(atPath: sdkPath) else { return nil }

    // Check for old/unused platform versions and system images
    var cleanablePaths: [String] = []
    var totalSize: UInt64 = 0

    let systemImagesPath = "\(sdkPath)/system-images"
    if fm.fileExists(atPath: systemImagesPath) {
        let size = directorySize(at: systemImagesPath)
        if size > 100_000_000 {
            totalSize += size
            cleanablePaths.append(systemImagesPath)
        }
    }

    let cachePath = "\(sdkPath)/.temp"
    if fm.fileExists(atPath: cachePath) {
        let size = directorySize(at: cachePath)
        totalSize += size
        cleanablePaths.append(cachePath)
    }

    guard totalSize > 100_000_000 else { return nil }
    return CleanItem(
        name: "Android SDK Extras",
        detail: "System images & temp files",
        sizeBytes: totalSize
    ) {
        var success = true
        for path in cleanablePaths {
            if !removeDirectory(path) { success = false }
        }
        return success
    }
}

// MARK: - Main

func scanAll() -> [CleanItem] {
    let scanners: [() -> CleanItem?] = [
        scanXcodeDerivedData,
        scanXcodeArchives,
        scanSimulatorDeviceCaches,
        scanOldSimulatorRuntimes,
        scanYarnCache,
        scanHomebrewCache,
        scanCocoaPodsCache,
        scanPipCache,
        scanNpmCache,
        scanPnpmStore,
        scanGradleCache,
        scanDartPubCache,
        scanAdobeCache,
        scanPlaywrightCache,
        scanGeneralCaches,
        scanAndroidSDK,
        scanTimeMachineSnapshots,
        scanDownloads,
    ]

    var items: [CleanItem] = []
    for scanner in scanners {
        if let item = scanner() {
            items.append(item)
        }
    }

    // Sort by size descending
    items.sort { $0.sizeBytes > $1.sizeBytes }
    return items
}

func printHeader() {
    print("")
    print(colored("  macclean", .bold) + colored(" — Mac Storage Cleanup Tool", .dim))
    print(colored("  ─────────────────────────────────────────", .dim))
    print("")
}

func printSummary(_ items: [CleanItem], freeSpace: UInt64) {
    let numWidth = 4
    let nameWidth = 30
    let detailWidth = 40

    print(colored("  #   Category                       Size           Detail", .bold))
    print(colored("  ──  ─────────────────────────────  ─────────────  ──────────────────────────────", .dim))

    for (i, item) in items.enumerated() {
        let num = String(format: "%\(numWidth - 2)d", i + 1)
        let name = item.name.padding(toLength: nameWidth, withPad: " ", startingAt: 0)
        let size = formatBytes(item.sizeBytes).padding(toLength: 13, withPad: " ", startingAt: 0)
        let detail = item.detail.prefix(detailWidth)

        let sizeColor: Color = item.sizeBytes > 1_000_000_000 ? .red :
                                item.sizeBytes > 100_000_000 ? .yellow : .green
        print("  \(colored(num, .cyan))  \(name)  \(colored(size, sizeColor))  \(colored(String(detail), .dim))")
    }

    let totalBytes = items.reduce(UInt64(0)) { $0 + $1.sizeBytes }
    print(colored("  ──  ─────────────────────────────  ─────────────", .dim))
    print("      \(colored("Total cleanable:".padding(toLength: nameWidth, withPad: " ", startingAt: 0), .bold))  \(colored(formatBytes(totalBytes), .bold))")
    print("      \(colored("Current free space:".padding(toLength: nameWidth, withPad: " ", startingAt: 0), .dim))  \(colored(formatBytes(freeSpace), .dim))")
    print("")
}

func promptSelection(count: Int) -> [Int] {
    print(colored("  Select items to clean (e.g. 1,3,5 or \"all\", q to quit): ", .cyan), terminator: "")
    guard let input = readLine()?.trimmingCharacters(in: .whitespaces).lowercased() else {
        return []
    }

    if input == "q" || input == "quit" || input == "exit" {
        return []
    }

    if input == "all" {
        return Array(0..<count)
    }

    var indices: [Int] = []
    let parts = input.components(separatedBy: CharacterSet(charactersIn: ", "))
    for part in parts {
        let trimmed = part.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { continue }

        // Support ranges like 1-5
        if trimmed.contains("-") {
            let rangeParts = trimmed.components(separatedBy: "-")
            if rangeParts.count == 2,
               let start = Int(rangeParts[0]),
               let end = Int(rangeParts[1]),
               start >= 1 && end <= count && start <= end {
                for i in start...end {
                    indices.append(i - 1)
                }
            }
        } else if let num = Int(trimmed), num >= 1, num <= count {
            indices.append(num - 1)
        }
    }

    return Array(Set(indices)).sorted()
}

func cleanItems(_ items: [CleanItem], indices: [Int]) -> UInt64 {
    var totalFreed: UInt64 = 0
    print("")

    for idx in indices {
        let item = items[idx]
        print("  Cleaning \(colored(item.name, .yellow))...", terminator: "")
        fflush(stdout)

        let success = item.cleanAction()
        if success {
            print(" \(colored("done", .green)) (\(formatBytes(item.sizeBytes)))")
            totalFreed += item.sizeBytes
        } else {
            print(" \(colored("partial", .yellow))")
        }
    }

    return totalFreed
}

// MARK: - Entry Point

printHeader()

print(colored("  Scanning your Mac for cleanable files...", .blue))
print("")

let items = scanAll()

if items.isEmpty {
    print(colored("  Your Mac is already clean! Nothing to remove.", .green))
    print("")
    exit(0)
}

let freeSpaceBefore = getFreeSpace()
printSummary(items, freeSpace: freeSpaceBefore)

let selected = promptSelection(count: items.count)

if selected.isEmpty {
    print("")
    print(colored("  No items selected. Exiting.", .dim))
    print("")
    exit(0)
}

// Confirm
let selectedTotal = selected.reduce(UInt64(0)) { $0 + items[$1].sizeBytes }
print("")
print("  Will clean \(colored(String(selected.count), .bold)) item(s) totaling \(colored(formatBytes(selectedTotal), .red))")
print(colored("  Proceed? (y/n): ", .cyan), terminator: "")
fflush(stdout)

guard let confirm = readLine()?.lowercased(), confirm == "y" || confirm == "yes" else {
    print(colored("  Cancelled.", .dim))
    print("")
    exit(0)
}

let totalFreed = cleanItems(items, indices: selected)

let freeSpaceAfter = getFreeSpace()

print("")
print(colored("  ─────────────────────────────────────────", .dim))
print("  \(colored("Freed:", .bold))       \(colored(formatBytes(totalFreed), .green))")
print("  \(colored("Free space:", .bold))  \(colored(formatBytes(freeSpaceBefore), .dim)) → \(colored(formatBytes(freeSpaceAfter), .green))")
print("")
