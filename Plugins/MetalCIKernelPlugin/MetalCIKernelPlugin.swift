import Foundation
import PackagePlugin

/// Compiles Core Image Metal kernels (`Metal/*.metal`) into `.metallib` resources.
@main
struct MetalCIKernelPlugin: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) async throws -> [Command] {
        let packagePath = context.package.directoryURL.path(percentEncoded: false)
        let workPath = context.pluginWorkDirectoryURL.path(percentEncoded: false)
        let packageDirectory = URL(
            filePath: packagePath.removingPercentEncoding ?? packagePath,
            directoryHint: .isDirectory)
        let workDirectory = URL(
            filePath: workPath.removingPercentEncoding ?? workPath,
            directoryHint: .isDirectory)
        let metalDir = packageDirectory.appending(path: "Metal")
        let names = try FileManager.default.contentsOfDirectory(
            atPath: metalDir.path(percentEncoded: false))
            .filter { $0.hasSuffix(".metal") }

        return names.map { file in
            let stem = (file as NSString).deletingPathExtension
            let metal = metalDir.appending(path: file)
            let air = workDirectory.appending(path: "\(stem).air")
            let metallib = workDirectory.appending(path: "\(stem).metallib")
            return .buildCommand(
                displayName: "Compile CI kernel \(file)",
                executable: URL(filePath: "/bin/sh"),
                arguments: [
                    "-c",
                    "xcrun metal -c -fcikernel '\(metal.path(percentEncoded: false))' " +
                    "-o '\(air.path(percentEncoded: false))' && " +
                    "xcrun metallib -cikernel '\(air.path(percentEncoded: false))' " +
                    "-o '\(metallib.path(percentEncoded: false))'",
                ],
                inputFiles: [metal],
                outputFiles: [metallib])
        }
    }
}
