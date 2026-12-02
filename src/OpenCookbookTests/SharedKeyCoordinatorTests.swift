//
//  SharedKeyCoordinatorTests.swift
//  OpenCookbookTests
//
//  Tests for SharedKeyCoordinator
//

import Testing
@testable import OpenCookbook

@MainActor
@Suite("SharedKeyCoordinator Tests")
struct SharedKeyCoordinatorTests {

    @Test("keyDidChange bumps the revision")
    func keyRevision() {
        let coordinator = SharedKeyCoordinator()
        #expect(coordinator.keyRevision == 0)
        coordinator.keyDidChange()
        coordinator.keyDidChange()
        #expect(coordinator.keyRevision == 2)
    }
}
