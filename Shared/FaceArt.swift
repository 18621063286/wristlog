import SwiftUI
import UIKit

enum FaceArt {
    static func image(_ name: String) -> Image {
        if let url = Bundle.main.url(forResource: name, withExtension: "jpg"),
           let uiImage = UIImage(contentsOfFile: url.path) {
            return Image(uiImage: uiImage)
        }
        return Image(systemName: "circle")
    }
}
