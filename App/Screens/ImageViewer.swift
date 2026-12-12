import SwiftUI
import UIKit

/// A picture on the whole screen: black behind it, pinch or double-tap to zoom, drag down to close, Share at the top.
/// Decoded once at up to 2400 px by the image cache, off the main thread.
struct ImageViewer: View {
    let url: URL

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var zoomed = false
    @State private var drag: CGFloat = 0

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image {
                ZoomableImage(image: image, zoomed: $zoomed)
                    .ignoresSafeArea()
                    .offset(y: drag)
                    .scaleEffect(1 - min(0.15, abs(drag) / 2000))
            } else {
                ProgressView().tint(.white)
            }
        }
        .overlay(alignment: .top) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: Size.target, height: Size.target)
                }
                .accessibilityLabel("Close")
                .accessibilityIdentifier("viewer.close")
                Spacer()
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up").font(.body.weight(.semibold)).frame(width: Size.target, height: Size.target)
                }
                .accessibilityLabel("Share")
                .accessibilityIdentifier("viewer.share")
            }
            .foregroundStyle(.white)
            .padding(.horizontal, Space.s2)
            .opacity(1 - min(1, abs(drag) / 120))
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 12)
                .onChanged { value in
                    guard !zoomed, value.translation.height > 0, abs(value.translation.height) > abs(value.translation.width) else { return }
                    drag = value.translation.height
                }
                .onEnded { value in
                    if !zoomed, value.translation.height > 120 || value.predictedEndTranslation.height > 400 {
                        dismiss()
                    } else {
                        withAnimation(.spring(duration: 0.25)) { drag = 0 }
                    }
                }
        )
        .statusBarHidden()
        .task { image = await ImageCache.shared.image(.init(url: url, maxPixel: 2400)) }
        .accessibilityIdentifier("image.viewer")
    }
}

/// A scroll view that zooms its picture from 1x to 4x; the picture always fits the screen at 1x.
private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage
    @Binding var zoomed: Bool

    func makeUIView(context: Context) -> Scroll {
        let scroll = Scroll()
        scroll.delegate = context.coordinator
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 4
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.backgroundColor = .clear
        scroll.imageView.contentMode = .scaleAspectFit
        scroll.addSubview(scroll.imageView)
        let double = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        double.numberOfTapsRequired = 2
        scroll.addGestureRecognizer(double)
        context.coordinator.scroll = scroll
        return scroll
    }

    func updateUIView(_ scroll: Scroll, context: Context) {
        context.coordinator.parent = self
        if scroll.imageView.image !== image { scroll.imageView.image = image }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Scroll: UIScrollView {
        let imageView = UIImageView()

        override func layoutSubviews() {
            super.layoutSubviews()
            if zoomScale == 1 { imageView.frame = bounds }
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: ZoomableImage
        weak var scroll: Scroll?

        init(parent: ZoomableImage) { self.parent = parent }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { (scrollView as? Scroll)?.imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            let zoomed = scrollView.zoomScale > 1.01
            if parent.zoomed != zoomed { parent.zoomed = zoomed }
        }

        @objc func doubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scroll else { return }
            if scroll.zoomScale > 1.01 {
                scroll.setZoomScale(1, animated: true)
            } else {
                let point = gesture.location(in: scroll.imageView)
                let size = CGSize(width: scroll.bounds.width / 2.5, height: scroll.bounds.height / 2.5)
                scroll.zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
            }
        }
    }
}
