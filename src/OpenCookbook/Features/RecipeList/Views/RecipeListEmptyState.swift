//
//  RecipeListEmptyState.swift
//  OpenCookbook
//
//  Empty state view for recipe list
//

import SwiftUI

/// Empty state view shown when there are no recipes
struct RecipeListEmptyState: View {

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "book.closed")
                .font(.system(size: 80))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            Text("No Recipes Yet")
                .font(.title2)
                .fontWeight(.semibold)
                .foregroundStyle(.primary)

            Text("Tap + to add a recipe, or put .md files in your recipe folder.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .padding()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("No recipes. Tap Add Recipe to add one, or put .md files in your recipe folder.")
    }
}

// MARK: - Previews

#Preview {
    RecipeListEmptyState()
}

#Preview("In Navigation Stack") {
    NavigationStack {
        RecipeListEmptyState()
            .navigationTitle("Recipes")
    }
}
