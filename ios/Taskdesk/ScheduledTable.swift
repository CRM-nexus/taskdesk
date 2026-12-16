import SwiftUI

/// The Scheduled page as a table (web TaskPages.tsx `ScheduledPage`): one row per schedule (a chat's job), columns Job
/// (its state as a mark: a dot while it runs, a pause icon when paused, the needs-you mark), Schedule (only when wide),
/// Next and Last (an icon: check reported, minus nothing new, x failed, and the time; the report on a long press). The
/// row opens its chat; its ⋯ menu (and a long press on the row) has Run now, Pause or Resume and Delete. Android has the
/// same in ui/TaskListScreen.kt.
struct ScheduledRows: View {
    @EnvironmentObject var store: Store
    @Environment(\.horizontalSizeClass) private var size
    let tasks: [TaskItem]
    let open: (String) -> Void
    @State private var deleting: Row?

    struct Row: Identifiable, Equatable {
        let task: TaskItem
        let job: TaskItem.Workflow.Job
        let index: Int
        var id: String { "\(task.id)/\(job.id ?? String(index))" }
    }

    /// Running first, then needing you, then by next run, paused last (web ScheduledPage, Android ScheduledTable).
    private var rows: [Row] {
        let all = tasks.flatMap { t in (t.workflow?.jobs ?? []).enumerated().map { Row(task: t, job: $1, index: $0) } }
        func rank(_ r: Row) -> Int {
            if r.task.busy || r.task.status == "working" { return 0 }
            if r.task.needsYou { return 1 }
            if r.job.paused != nil { return 3 }
            return 2
        }
        return all.sorted { a, b in
            let ra = rank(a), rb = rank(b)
            if ra != rb { return ra < rb }
            return (a.job.nextRunAt ?? Double.greatestFiniteMagnitude) < (b.job.nextRunAt ?? Double.greatestFiniteMagnitude)
        }
    }
    private var wide: Bool { size == .regular }

    var body: some View {
        let rows = self.rows
        Section {
            ForEach(rows) { r in line(r) }
        } header: {
            // The table's head: the columns' names, aligned with the rows below (the ⋯ menu's room at the end).
            HStack(spacing: 6) {
                Text(tr("Job")).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 22)
                if wide { Text(tr("Schedule")).frame(maxWidth: .infinity, alignment: .leading) }
                Text(tr("Next")).frame(width: Self.nextW, alignment: .leading)
                Text(tr("Last")).frame(width: Self.lastW, alignment: .leading)
                Color.clear.frame(width: 28, height: 1)
            }
            .font(.caption2.weight(.semibold)).foregroundStyle(Palette.inkMuted).textCase(nil)
            .accessibilityHidden(true)
        }
        .confirmationDialog(deleting.map { tr("Delete the schedule {name}?", ["name": $0.job.title ?? CronText.words($0.job.cron)]) } ?? "", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button(tr("Delete"), role: .destructive) {
                if let r = deleting { scheduledDelete(r) }
                deleting = nil
            }
        } message: { Text(tr("The chat stays; it no longer runs on this schedule.")) }
    }

    static let nextW: CGFloat = 56
    static let lastW: CGFloat = 80

    private func line(_ r: Row) -> some View {
        let t = r.task, j = r.job
        let name = (j.title?.isEmpty == false ? j.title : nil) ?? t.title
        let paused = j.paused != nil
        let next = paused ? tr("paused") : j.nextRunAt.map { BotStats.when($0) } ?? "–"
        let last = Self.last(j)
        let about = [name != t.title ? tr("Chat: {name}", ["name": t.title]) : nil, wide ? nil : CronText.words(j.cron)].compactMap { $0 }.joined(separator: " · ")
        return HStack(spacing: 6) {
            Button { open(t.id) } label: {
                HStack(spacing: 6) {
                    HStack(spacing: 6) {
                        mark(t, paused: paused).frame(width: 16, height: 20)
                        Text(name).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink).lineLimit(1)
                            .tipOnHold(about.isEmpty ? nil : "\(name) · \(about)")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if wide {
                        Text(CronText.words(j.cron)).font(.caption).foregroundStyle(Palette.inkMuted).lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Text(next).font(.caption).foregroundStyle(paused ? Palette.inkFaint : Palette.inkMuted).lineLimit(1)
                        .frame(width: Self.nextW, alignment: .leading)
                    HStack(spacing: 3) {
                        if let s = last.symbol { Image(systemName: s).font(.system(size: 12, weight: .semibold)).foregroundStyle(last.tone.color) }
                        Text(last.when).font(.caption).foregroundStyle(last.tone == .bad ? Palette.danger : Palette.inkMuted).lineLimit(1)
                    }
                    .frame(width: Self.lastW, alignment: .leading)
                    .tipOnHold(last.tip)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu { menu(r) } label: {
                Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.inkMuted)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(tr("More actions"))
        }
        .contextMenu { menu(r) }
        .listRowBackground(Palette.surface)
        .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 6))
    }

    @ViewBuilder private func menu(_ r: Row) -> some View {
        let paused = r.job.paused != nil
        let own = store.canOwn(r.task)
        Button(tr("Run now"), systemImage: "play") { scheduledRunNow(r) }.disabled(r.job.id == nil || store.offline)
        Button(paused ? tr("Resume") : tr("Pause"), systemImage: paused ? "arrow.clockwise" : "pause") { scheduledPause(r, paused: paused) }
            .disabled(r.job.id == nil || store.offline)
        if own {
            Divider()
            Button(tr("Delete"), systemImage: "trash", role: .destructive) { deleting = r }.disabled(r.job.id == nil || store.offline)
        }
    }

    /// Run now, Pause, Resume and Delete of one schedule: the same calls as the web's row (and a Bot's sheet).
    private func scheduledRunNow(_ r: Row) { act(r, "run-job") }
    private func scheduledPause(_ r: Row, paused: Bool) { act(r, paused ? "resume-job" : "pause-job") }
    private func scheduledDelete(_ r: Row) { act(r, "unschedule") }
    private func act(_ r: Row, _ action: String) {
        guard let id = r.job.id else { return }
        Haptics.decide()
        Task { _ = await store.run(r.task.id, action, body: ["jobId": id]) }
    }

    /// The job's state mark: a dot while its chat works, the needs-you mark, a pause icon, else a muted dot.
    @ViewBuilder private func mark(_ t: TaskItem, paused: Bool) -> some View {
        if t.needsYou {
            Dot(tone: .accent, label: tr("Needs you")).tipOnHold(tr("Needs you"))
        } else if t.busy || t.status == "working" {
            Dot(tone: .ok, label: tr("Running")).tipOnHold(tr("Running"))
        } else if paused {
            Image(systemName: "pause.fill").font(.system(size: 11)).foregroundStyle(.orange).tipOnHold(tr("Paused"))
        } else {
            Dot(tone: .muted, label: tr("Waiting for its next run")).tipOnHold(tr("Waiting for its next run"))
        }
    }

    /// How the last run ended (web `lastRun`): its icon, the time since and the whole report for the long press.
    static func last(_ j: TaskItem.Workflow.Job) -> (symbol: String?, tone: IconTone, when: String, tip: String) {
        if let l = j.last {
            let how = l.end == "failed" ? tr("Failed") : l.end == "quiet" ? tr("Nothing new") : tr("Reported")
            let when = IconCol.ago(l.at)
            let text = l.text.count > 400 ? String(l.text.prefix(397)) + "…" : l.text
            return (l.end == "failed" ? "xmark" : l.end == "quiet" ? "minus" : "checkmark",
                    l.end == "failed" ? .bad : l.end == "quiet" ? .plain : .ok, when, "\(how) · \(when)" + (text.isEmpty ? "" : ": \(text)"))
        }
        if let at = j.lastRunAt { let w = IconCol.ago(at); return (nil, .plain, w, w) }
        return (nil, .plain, "–", tr("Not run yet"))
    }
}
