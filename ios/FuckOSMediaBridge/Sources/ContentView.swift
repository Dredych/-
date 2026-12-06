import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: BridgeViewModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Media Bridge")
                        .font(.system(size: 30, weight: .semibold))
                    Text("Перенос видео и фото из FuckOS в медиатеку iPhone")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if model.jobs.isEmpty {
                    VStack(spacing: 12) {
                        Spacer()
                        Image(systemName: "iphone.and.arrow.forward")
                            .font(.system(size: 42, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("Очередь пуста").font(.headline)
                        Text(model.message)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    List(model.jobs) { job in
                        HStack(spacing: 12) {
                            Image(systemName: "film.stack")
                                .foregroundStyle(.purple)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(job.name).font(.headline)
                                Text("\(job.itemCount) файлов").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                    .listStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack { Text(model.message).font(.caption); Spacer(); Text("\(Int(model.progress * 100))%").font(.caption.monospacedDigit()) }
                    ProgressView(value: model.progress)
                }

                Button {
                    model.importAll()
                } label: {
                    Label(model.busy ? "Импортирую…" : "Импортировать всё", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.purple)
                .controlSize(.large)
                .disabled(model.busy || model.jobs.isEmpty)
            }
            .padding(20)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { model.refresh() } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(model.busy)
                }
            }
            .task { model.refresh() }
            .onChange(of: scenePhase) { phase in
                if phase == .active { model.refresh() }
            }
        }
    }
}

