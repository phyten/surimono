import Foundation

@testable import Snapshots

/// Makes `folder` a repository with one commit on master and a local identity, so commits work on any machine.
func initRepository(_ folder: URL) throws {
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    let git = Git(repo: folder)
    try git.run(["init", "--quiet", "-b", "master"])
    try git.run(["config", "user.name", "Fixture"])
    try git.run(["config", "user.email", "fixture@example.invalid"])
    try write(Data("readme\n".utf8), folder.appendingPathComponent("README"))
    try git.run(["add", "README"])
    try git.run(["commit", "--quiet", "-m", "init"])
}

/// A throwaway repository at `<scratch>/main`; the caller removes `<scratch>`.
func scratchRepository() throws -> URL {
    let root = fm.temporaryDirectory.appendingPathComponent("snapshots-" + UUID().uuidString)
        .resolvingSymlinksInPath()
    let repo = root.appendingPathComponent("main")
    try initRepository(repo)
    return repo
}
