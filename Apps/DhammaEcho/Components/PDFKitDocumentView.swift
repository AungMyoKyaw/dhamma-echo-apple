import PDFKit
import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

@MainActor
final class PDFPageObserverCoordinator: NSObject {
    var currentPageIndex: Binding<Int>
    var onPageChanged: (Int) -> Void
    private var observer: NSObjectProtocol?

    init(currentPageIndex: Binding<Int>, onPageChanged: @escaping (Int) -> Void) {
        self.currentPageIndex = currentPageIndex
        self.onPageChanged = onPageChanged
    }

    func observe(_ pdfView: PDFView) {
        observer = NotificationCenter.default.addObserver(
            forName: .PDFViewPageChanged,
            object: pdfView,
            queue: .main
        ) { [weak self, weak pdfView] _ in
            Task { @MainActor [weak self, weak pdfView] in
                guard let self,
                      let pdfView,
                      let doc = pdfView.document,
                      let page = pdfView.currentPage else { return }
                let idx = doc.index(for: page)
                guard idx != NSNotFound else { return }
                if self.currentPageIndex.wrappedValue != idx {
                    self.currentPageIndex.wrappedValue = idx
                    self.onPageChanged(idx)
                }
            }
        }
    }

    isolated deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

@MainActor
private func makeConfiguredPDFView(
    document: PDFDocument,
    initialPageIndex: Int,
    coordinator: PDFPageObserverCoordinator
) -> PDFView {
    let view = PDFView()
    view.autoScales = true
    view.displayMode = .singlePageContinuous
    view.document = document
    let clamped = max(0, min(initialPageIndex, max(document.pageCount - 1, 0)))
    if let page = document.page(at: clamped) {
        view.go(to: page)
    }
    coordinator.observe(view)
    return view
}

@MainActor
private func syncPDFView(
    _ pdfView: PDFView,
    document: PDFDocument,
    currentPageIndex: Binding<Int>,
    onPageChanged: @escaping (Int) -> Void,
    coordinator: PDFPageObserverCoordinator
) {
    coordinator.currentPageIndex = currentPageIndex
    coordinator.onPageChanged = onPageChanged
    if pdfView.document !== document {
        pdfView.document = document
    } else if let current = pdfView.currentPage,
              document.index(for: current) != currentPageIndex.wrappedValue {
        let clamped = max(0, min(currentPageIndex.wrappedValue, max(document.pageCount - 1, 0)))
        if let target = document.page(at: clamped) {
            pdfView.go(to: target)
        }
    }
}

#if os(macOS)
struct PDFKitDocumentView: NSViewRepresentable {
    let document: PDFDocument
    let initialPageIndex: Int
    @Binding var currentPageIndex: Int
    let onPageChanged: (Int) -> Void

    func makeCoordinator() -> PDFPageObserverCoordinator {
        PDFPageObserverCoordinator(currentPageIndex: $currentPageIndex, onPageChanged: onPageChanged)
    }

    func makeNSView(context: Context) -> PDFView {
        makeConfiguredPDFView(document: document, initialPageIndex: initialPageIndex, coordinator: context.coordinator)
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        syncPDFView(
            nsView,
            document: document,
            currentPageIndex: $currentPageIndex,
            onPageChanged: onPageChanged,
            coordinator: context.coordinator
        )
    }
}
#elseif os(iOS)
struct PDFKitDocumentView: UIViewRepresentable {
    let document: PDFDocument
    let initialPageIndex: Int
    @Binding var currentPageIndex: Int
    let onPageChanged: (Int) -> Void

    func makeCoordinator() -> PDFPageObserverCoordinator {
        PDFPageObserverCoordinator(currentPageIndex: $currentPageIndex, onPageChanged: onPageChanged)
    }

    func makeUIView(context: Context) -> PDFView {
        makeConfiguredPDFView(document: document, initialPageIndex: initialPageIndex, coordinator: context.coordinator)
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        syncPDFView(
            uiView,
            document: document,
            currentPageIndex: $currentPageIndex,
            onPageChanged: onPageChanged,
            coordinator: context.coordinator
        )
    }
}
#endif
