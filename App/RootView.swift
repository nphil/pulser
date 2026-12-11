import SwiftUI

struct RootView: View {
    /// The name the phone shows, from Config/Brand.xcconfig through the Info.plist.
    private let brandName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ""

    var body: some View {
        Text(brandName)
            .font(.largeTitle)
    }
}
