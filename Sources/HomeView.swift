import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @Environment(AppModel.self) var model

    var body: some View {
        NavigationStack {
            GeometryReader { area in
                // The Duo opened out is wide enough for cartridge and choices side by side.
                let wide = area.size.width > 620 && area.size.width > area.size.height * 0.9
                ScrollView {
                    Group {
                        if wide {
                            HStack(alignment: .center, spacing: 36) {
                                cartridge.frame(maxWidth: 360)
                                choices.frame(maxWidth: 300)
                            }
                        } else {
                            VStack(spacing: 28) { cartridge; choices }.frame(maxWidth: 520)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, minHeight: area.size.height)
                }
            }
            .background(Retro.back.ignoresSafeArea())
            .foregroundStyle(Retro.ink)
            .font(Retro.font())
            .toolbar {
                // top-left only: the Duo's camera sits top-right
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { SettingsView() } label: { Image(systemName: "gearshape") }
                }
            }
        }
    }

    private var cartridge: some View {
        VStack(spacing: 16) {
            Text("ROMredo").font(Retro.font(.largeTitle, .heavy)).foregroundStyle(Retro.accent)
            Button {
                FilePicker.present(types: [.item], copy: true) { model.insert($0) }
            } label: {
                VStack(spacing: 10) {
                    if let rom = model.rom {
                        Text(rom.searchName).font(Retro.font(.title3, .bold)).lineLimit(3)
                        Text(rom.console.uppercased()).foregroundStyle(Retro.accent)
                        Text([rom.code, ByteCountFormatter.string(fromByteCount: Int64(rom.size), countStyle: .file),
                              "crc " + rom.crc32].filter { !$0.isEmpty }.joined(separator: "  "))
                            .font(Retro.font(.caption2)).foregroundStyle(Retro.dim)
                    } else {
                        Image(systemName: "arrow.down.to.line").font(.largeTitle).foregroundStyle(Retro.accent)
                        Text("INSERT ROM").font(Retro.font(.title3, .bold))
                        Text("your own dump").font(Retro.font(.caption)).foregroundStyle(Retro.dim)
                    }
                }
                .multilineTextAlignment(.center)
                .padding(20)
                .frame(maxWidth: .infinity, minHeight: 210)
                .overlay(Cartridge().stroke(model.rom == nil ? Retro.dim : Retro.accent,
                                            style: StrokeStyle(lineWidth: 2, dash: model.rom == nil ? [8, 6] : [])))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Status(busy: model.busy, error: model.error)
        }
    }

    private var choices: some View {
        VStack(spacing: 18) {
            if let rom = model.rom {
                NavigationLink("Patch it") { PatchView(rom: rom) }.buttonStyle(RetroButton(filled: true))
                NavigationLink("Recompile") { RecompView(rom: rom) }.buttonStyle(RetroButton())
                Button("eject") { model.eject() }.font(Retro.font(.footnote)).foregroundStyle(Retro.dim)
            } else {
                Text("then pick: patch it, or recompile")
                    .font(Retro.font(.footnote)).foregroundStyle(Retro.dim).multilineTextAlignment(.center)
            }
        }
    }
}

/// A cartridge outline with the clipped corner.
struct Cartridge: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - 28, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + 28))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
