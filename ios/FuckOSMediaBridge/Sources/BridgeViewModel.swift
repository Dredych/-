import Combine
import Foundation

@MainActor
final class BridgeViewModel: ObservableObject {
    @Published var jobs: [PendingJob] = []
    @Published var busy = false
    @Published var progress = 0.0
    @Published var message = "Подключите iPhone к ПК и передайте медиапроект"
    @Published var lastResult: BridgeResult?

    private let service = MediaImportService()

    func refresh() {
        jobs = service.pendingJobs()
        if !busy {
            message = jobs.isEmpty ? "Новых медиапроектов нет" : "Готово к импорту: \(jobs.count)"
            let cleanup = service.pendingCleanupJobs()
            if !cleanup.isEmpty { cleanupJobs(cleanup); return }
            let automatic = jobs.filter { $0.autoImport }
            if !automatic.isEmpty { importJobs(automatic) }
        }
    }

    private func cleanupJobs(_ directories: [URL]) {
        guard !busy else { return }
        busy = true
        Task {
            for directory in directories {
                do {
                    try await service.cleanupJob(at: directory)
                    message = "Видео удалено с устройства"
                } catch {
                    message = "Очистка: \(error.localizedDescription)"
                }
            }
            busy = false
            refresh()
        }
    }

    func importAll() {
        guard !busy, !jobs.isEmpty else { return }
        importJobs(jobs)
    }

    private func importJobs(_ queue: [PendingJob]) {
        guard !busy, !queue.isEmpty else { return }
        busy = true
        progress = 0
        Task {
            do {
                for (index, job) in queue.enumerated() {
                    let result = try await service.importJob(job) { [weak self] itemProgress, text in
                        Task { @MainActor in
                            self?.progress = (Double(index) + itemProgress) / Double(queue.count)
                            self?.message = "\(job.name): \(text)"
                        }
                    }
                    lastResult = result
                }
                message = "Все файлы импортированы"
                progress = 1
            } catch {
                message = error.localizedDescription
            }
            busy = false
            refresh()
        }
    }
}

