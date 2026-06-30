import Foundation

final class SpaceService {
    let spacesAPI = HammerspoonSpaces()
    var displays: [DisplayInfo] = []
    var desktopSpaceIDByDisplayID: [String: [Int: SpaceID]] = [:]
    var managedDisplayIDByDisplayID: [String: String] = [:]
}
