//
//  RecipeSortMenu.swift
//  OpenCookbook
//
//  The library's sort button, next to the add button
//

import SwiftUI

struct RecipeSortMenu: View {
    @Binding var sortOrder: RecipeSortOrder

    var body: some View {
        Menu {
            Picker("Sort By", selection: $sortOrder) {
                ForEach(RecipeSortOrder.allCases) { order in
                    Text(order.title).tag(order)
                }
            }
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
        }
        .accessibilityValue(sortOrder.title)
    }
}
