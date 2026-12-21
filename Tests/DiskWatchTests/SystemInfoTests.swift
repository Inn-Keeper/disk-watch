import Testing
@testable import DiskWatch

@Test func freeSpaceIsPlausible() throws {
    let free = try SystemInfo.freeBytes()
    #expect(free > 0 && free < 100_000_000_000_000)
}
