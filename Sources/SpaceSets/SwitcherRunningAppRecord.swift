import AppKit
import ApplicationServices
import Carbon
import CoreGraphics
import Foundation
import ServiceManagement

struct SwitcherRunningAppRecord {
    var id: String
    var stableID: String
    var aliases: Set<String>
    var application: NSRunningApplication
    var usesRuntimeIdentifier: Bool
    var displayNameOverride: String?
    var iconPathOverride: String?
}
