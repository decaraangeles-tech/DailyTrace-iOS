import SwiftUI

struct TraceCalendarSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appPalette) private var palette

    let selectedDate: String
    let todayDate: String
    let recordedDates: Set<String>
    let onSelectDate: (String) -> Void

    @State private var displayedMonth: Date

    private let weekdays = ["日", "一", "二", "三", "四", "五", "六"]
    private let cal = Calendar.current

    init(selectedDate: String, todayDate: String, recordedDates: Set<String>, onSelectDate: @escaping (String) -> Void) {
        self.selectedDate = selectedDate
        self.todayDate = todayDate
        self.recordedDates = recordedDates
        self.onSelectDate = onSelectDate
        let d = DateFormatting.date(from: selectedDate)
        let comps = Calendar.current.dateComponents([.year, .month], from: d)
        _displayedMonth = State(initialValue: Calendar.current.date(from: comps) ?? Date())
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                HStack {
                    Button {
                        shiftMonth(-1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(palette.cardSurface))
                    }
                    Spacer()
                    Text(monthTitle)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Button {
                        shiftMonth(1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(palette.cardSurface))
                    }
                }
                .foregroundStyle(palette.textPrimary)
                .padding(.horizontal)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 10) {
                    ForEach(weekdays, id: \.self) { wd in
                        Text(wd)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.textSecondary)
                    }

                    ForEach(daysGrid(), id: \.self) { item in
                        if let dayStr = item.dayString, let num = item.dayNumber {
                            let isSelected = (dayStr == selectedDate)
                            let isFuture = (dayStr > todayDate)
                            let hasTrace = recordedDates.contains(dayStr)
                            Button {
                                guard !isFuture else { return }
                                onSelectDate(dayStr)
                                dismiss()
                            } label: {
                                VStack(spacing: 4) {
                                    Text("\(num)")
                                        .font(.system(size: 15, weight: isSelected ? .bold : .medium))
                                        .foregroundStyle(
                                            isSelected ? palette.onAccent :
                                                (isFuture ? palette.textSecondary.opacity(0.35) : palette.textPrimary)
                                        )
                                        .frame(width: 36, height: 36)
                                        .background(
                                            Circle().fill(isSelected ? palette.accentPrimary : Color.clear)
                                        )
                                    Circle()
                                        .fill(hasTrace ? palette.accentPrimary : Color.clear)
                                        .frame(width: 5, height: 5)
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(isFuture)
                        } else {
                            Color.clear.frame(height: 45)
                        }
                    }
                }
                .padding(.horizontal)

                HStack(spacing: 6) {
                    Circle().fill(palette.accentPrimary).frame(width: 6, height: 6)
                    Text("圆点表示当天有足迹")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondary)
                }

                Spacer()
            }
            .padding(.top, 14)
            .background(palette.backgroundBase.ignoresSafeArea())
            .navigationTitle("选择日期")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("回到今天") {
                        onSelectDate(todayDate)
                        dismiss()
                    }
                    .foregroundStyle(palette.accentPrimary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(palette.textSecondary)
                }
            }
        }
    }

    private var monthTitle: String {
        let comps = cal.dateComponents([.year, .month], from: displayedMonth)
        return "\(comps.year ?? 2026) 年 \(comps.month ?? 1) 月"
    }

    private func shiftMonth(_ delta: Int) {
        if let next = cal.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = next
        }
    }

    private struct CalendarCell: Hashable {
        let id: Int
        let dayNumber: Int?
        let dayString: String?
    }

    private func daysGrid() -> [CalendarCell] {
        guard let range = cal.range(of: .day, in: .month, for: displayedMonth) else { return [] }
        let firstWeekday = cal.component(.weekday, from: displayedMonth) - 1 // 0 = Sun
        var cells: [CalendarCell] = []
        for i in 0..<firstWeekday {
            cells.append(CalendarCell(id: -(i + 1), dayNumber: nil, dayString: nil))
        }
        for day in range {
            if let d = cal.date(byAdding: .day, value: day - 1, to: displayedMonth) {
                cells.append(CalendarCell(id: day, dayNumber: day, dayString: DateFormatting.dayString(from: d)))
            }
        }
        return cells
    }
}
