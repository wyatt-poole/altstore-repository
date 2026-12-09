#if DEBUG
import SwiftUI

// Redesign mockups (REDESIGN.md). Debug builds only, not wired to the server.
// Launch with `-mockup today|detail|ask|review|week` to show one screen.

// MARK: - Bottom: Add or ask bar + floating tab bar

enum MockTab { case today, week, ask }

struct AddAskBar: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus")
                .font(.body.weight(.semibold))
                .foregroundStyle(DS.ink2)
            Text("Add or ask...")
                .foregroundStyle(DS.ink3)
            Spacer()
            Image(systemName: "mic.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DS.ink)
                .frame(width: 36, height: 36)
                .background(Circle().fill(DS.well))
        }
        .padding(.leading, 18)
        .padding(.trailing, 7)
        .frame(height: 50)
        .background(Capsule().fill(DS.card))
        .overlay(Capsule().strokeBorder(DS.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.06), radius: 14, y: 4)
    }
}

struct FloatingTabBar: View {
    var selected: MockTab

    var body: some View {
        HStack(spacing: 4) {
            item(.today, "sun.max", "Today")
            item(.week, "calendar", "Week")
            item(.ask, "sparkles", "Ask")
        }
        .padding(5)
        .floatingCapsule()
    }

    private func item(_ tab: MockTab, _ icon: String, _ title: String) -> some View {
        let on = tab == selected
        return VStack(spacing: 2) {
            Image(systemName: on && icon == "sun.max" ? "sun.max.fill" : icon)
                .font(.system(size: 18, weight: on ? .semibold : .regular))
            Text(title).font(.system(size: 10, weight: .medium))
        }
        .foregroundStyle(on ? DS.accent : DS.ink2)
        .frame(width: 72, height: 48)
        .background(Capsule().fill(on ? DS.well : Color.clear))
    }
}

/// The two floating layers at the bottom, over a fade so rows don't clash with them.
struct BottomChrome: View {
    var selected: MockTab
    var showInput = true

    var body: some View {
        VStack(spacing: 10) {
            if showInput { AddAskBar() }
            FloatingTabBar(selected: selected)
        }
        .padding(.horizontal, 20)
        .padding(.top, 36)
        .padding(.bottom, 4)
        .background(
            // Short fade, then solid page color, so rows never show between the two bars.
            VStack(spacing: 0) {
                LinearGradient(colors: [DS.bg.opacity(0), DS.bg], startPoint: .top, endPoint: .bottom)
                    .frame(height: 36)
                DS.bg
            }
            .ignoresSafeArea()
        )
    }
}
#endif
