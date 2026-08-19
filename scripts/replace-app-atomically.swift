#!/usr/bin/swift
import Foundation

guard CommandLine.arguments.count == 4 else {
    FileHandle.standardError.write(
        Data("usage: replace-app-atomically.swift CURRENT REPLACEMENT BACKUP_NAME\n".utf8)
    )
    exit(2)
}

let current = URL(fileURLWithPath: CommandLine.arguments[1])
let replacement = URL(fileURLWithPath: CommandLine.arguments[2])
let backupName = CommandLine.arguments[3]

guard current.path.hasPrefix("/"), replacement.path.hasPrefix("/"),
      !backupName.isEmpty, !backupName.contains("/") else {
    FileHandle.standardError.write(Data("error: invalid replacement arguments\n".utf8))
    exit(2)
}

do {
    _ = try FileManager.default.replaceItemAt(
        current,
        withItemAt: replacement,
        backupItemName: backupName,
        options: [.withoutDeletingBackupItem]
    )
} catch {
    FileHandle.standardError.write(Data("error: atomic replacement failed: \(error)\n".utf8))
    exit(1)
}
