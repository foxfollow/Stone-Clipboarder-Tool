//
//  QPItemList.swift
//  StoneClipboarderTool
//
//  Created by Heorhii Savoiskyi on 14.08.2025.
//

import SwiftUI

struct QPItemList: View {
    var filteredItems: [CBItem]
    @Binding var selectedIndex: Int
    @Binding var searchText: String
    var isLoading: Bool = false
    var hasMoreItems: Bool = true
    var ocrEnabled: Bool = false
    var isItemPinned: (CBItem) -> Bool = { _ in false }
    var onTogglePin: (CBItem) -> Void = { _ in }
    // Indices currently part of a Shift+Arrow multi-selection. nil = none.
    var multiSelectionRange: ClosedRange<Int>? = nil
    // Optional hook to clear the parent's multi-select anchor on direct row
    // taps (a click is treated as a fresh single-selection intent).
    var onClearMultiSelection: (() -> Void)? = nil
    let onLoadMore: () -> Void
    let performAction: () -> Void
    var onOpenPreview: ((CBItem) -> Void)?
    var onOpenTextEdit: ((CBItem) -> Void)?
    /// Opens the ⌥E editor (title, favorite, favorite order).
    var onEdit: ((CBItem) -> Void)?
    var badgeCategories: [ItemCategory] = []
    var showLanguage: Bool = false
    var showBadges: Bool = true
    var showImageText: Bool = true
    var showFormatting: Bool = false
    /// The ⌃ number that pastes a row (index, row count), nil = none.
    var pasteNumber: (Int, Int) -> Int? = { _, _ in nil }
    /// Leaves the search and shows row `index` in the whole list; nil while
    /// nothing filters it.
    var onShowInList: ((Int) -> Void)?
    /// Changes when the selected row has to be scrolled to even if its
    /// index is the same as before.
    var revealCount = 0

    var body: some View {
        if filteredItems.isEmpty {
            emptyState
        } else {
            itemsList
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 48))
                .foregroundStyle(.tertiary)

            Text("No items found")
                .font(.headline)
                .foregroundStyle(.secondary)

            if !searchText.isEmpty {
                Text("Try a different search term")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var itemsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(filteredItems.enumerated()), id: \.element.id) { index, item in
                        QPItemRow(
                            item: item,
                            isSelected: index == selectedIndex,
                            isInMultiSelection: multiSelectionRange?.contains(index) == true,
                            showOCRHint: ocrEnabled,
                            isPinned: isItemPinned(item),
                            badgeCategories: badgeCategories,
                            showLanguage: showLanguage,
                            showBadges: showBadges,
                            showImageText: showImageText,
                            showFormatting: showFormatting,
                            pasteNumber: pasteNumber(index, filteredItems.count),
                            onShowInList: onShowInList.map { show in { show(index) } }
                        )
                            .id(item.id)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                onClearMultiSelection?()
                                selectedIndex = index
                                performAction()
                            }
                            .contextMenu {
                                // Images open in Preview, files in their default app
                                if let onOpenPreview = onOpenPreview, shouldShowPreview(for: item) {
                                    Button(item.itemType == .file && !item.isImageFile ? "Open" : "Open in Preview") {
                                        onOpenPreview(item)
                                    }
                                }

                                // Open with TextEdit (for text/combined)
                                if let onOpenTextEdit = onOpenTextEdit, item.content != nil {
                                    Button("Open with TextEdit") {
                                        onOpenTextEdit(item)
                                    }
                                }

                                Divider()

                                if let onShowInList {
                                    Button("Show in List  ⌥S") {
                                        onShowInList(index)
                                    }
                                }

                                if let onEdit {
                                    Button("Edit Title & Favorite…  ⌥E") {
                                        onEdit(item)
                                    }
                                }

                                Button(isItemPinned(item) ? "Unpin from Screen" : "Pin to Screen") {
                                    onTogglePin(item)
                                }

                                Button("Copy") {
                                    onClearMultiSelection?()
                                    selectedIndex = index
                                    performAction()
                                }
                            }
                            .onAppear {
                                // Trigger load more when near the end
                                if shouldLoadMore(at: index) {
                                    onLoadMore()
                                }
                            }
                    }

                    // Loading indicator at bottom
                    if isLoading {
                        loadingIndicator
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: filteredItems.count)
            }
            .scrollIndicators(.automatic)
            .onAppear {
                // Scroll to top when items first appear
                if !filteredItems.isEmpty {
                    withAnimation(.none) {
                        proxy.scrollTo(filteredItems.first?.id, anchor: .top)
                    }
                }
            }
            .onChange(of: selectedIndex) { _, newIndex in
                // Smooth scroll to selected item
                if newIndex < filteredItems.count {
                    let selectedItem = filteredItems[newIndex]
                    withAnimation(.easeInOut(duration: 0.15)) {
                        proxy.scrollTo(selectedItem.id, anchor: .center)
                    }
                }
            }
            .onChange(of: revealCount) { _, _ in
                scrollToSelection(proxy)
                // Again once the rows are laid out: the list may just have
                // grown from a few matches to the whole history.
                DispatchQueue.main.async { scrollToSelection(proxy) }
            }
            .onChange(of: searchText) { _, _ in
                // Reset scroll position when search changes
                if !filteredItems.isEmpty {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(filteredItems.first?.id, anchor: .top)
                    }
                }
            }
        }
    }

    private func scrollToSelection(_ proxy: ScrollViewProxy) {
        guard filteredItems.indices.contains(selectedIndex) else { return }
        proxy.scrollTo(filteredItems[selectedIndex].id, anchor: .center)
    }

    @ViewBuilder
    private var loadingIndicator: some View {
        HStack(spacing: 8) {
            ProgressView()
                .scaleEffect(0.7)
                .frame(width: 16, height: 16)

            Text("Loading...")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(Color.clear)
    }

    private func shouldLoadMore(at index: Int) -> Bool {
        // Only trigger load more if:
        // 1. We have more items to load
        // 2. We're not currently loading
        // 3. We're near the end (last 3 items)
        // 4. We have at least 25 items (avoid triggering on small lists)
        return hasMoreItems && !isLoading && index >= filteredItems.count - 3
            && filteredItems.count >= 25
    }
    /// Every item but plain text can be opened: images (and the image of a
    /// text + image item) in Preview, files in their default app.
    private func shouldShowPreview(for item: CBItem) -> Bool {
        item.itemType != .text
    }
}

#Preview {
    QPItemList(
        filteredItems: [],
        selectedIndex: .constant(0),
        searchText: .constant(""),
        isLoading: false,
        hasMoreItems: true,
        onLoadMore: { /* preview dummy implementation */ },
        performAction: { /* preview dummy implementation */ },
        onOpenPreview: { _ in },
        onOpenTextEdit: { _ in }
    )
}
