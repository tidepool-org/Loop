//
//  InsulinDeliveryLog.swift
//  Loop
//
//  Created by Cameron Ingham on 3/25/25.
//  Copyright © 2025 LoopKit Authors. All rights reserved.
//

import LoopAlgorithm
import LoopKit
import LoopKitUI
import SwiftUI

struct InsulinDeliveryLog: View {
    
    @State private var viewModel: InsulinDeliveryLogViewModel
    @State var showingFilterMenu = false
    @State private var dayHeaderTracker = DayHeaderTracker()
    
    let onTapGesture: (DoseEntry) -> Void
    
    init(viewModel: InsulinDeliveryLogViewModel, onTapGesture: @escaping (DoseEntry) -> Void) {
        self.viewModel = viewModel
        self.onTapGesture = onTapGesture
    }
    
    private func totalInsulinDeliveredLabel(from total: LoopQuantity) -> some View {
        LabeledContent {
            Text(viewModel.totalDeliveredFormatter.string(from: total) ?? "Unknown")
                .foregroundStyle(.secondary)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text("Total Insulin Delivery")
                
                Text("since \(Calendar.current.startOfDay(for: Date()).formatted(date: .omitted, time: .shortened))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
    
    private var filterMenu: some View {
        Menu("Filter") {
            Button { } label: {
                Text("Filter")
                Text("Event")
            }
            
            Picker("Filter", selection: $viewModel.selectedFilterOption) {
                ForEach(InsulinDeliveryLogViewModel.FilterOptions.allCases, id: \.self) { option in
                    Text(option.localizedMenuTitle)
                        .tag(option)
                }
            }
        }
        .font(.body)
        .textCase(nil)
        .accessibilityValue(viewModel.selectedFilterOption.localizedMenuTitle)
    }
    
    private var isFiltered: Bool {
        viewModel.selectedFilterOption != .all
    }
    
    private var selectedFilterLabel: some View {
        HStack(spacing: 8) {
            Text("Filtered by:")
                .foregroundStyle(Color(UIColor.systemGray))
            
            HStack(spacing: 4) {
                Text(viewModel.selectedFilterOption.localizedMenuTitle)
                
                Button {
                    withAnimation {
                        viewModel.selectedFilterOption = .all
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
            }
            .padding(4)
            .padding(.leading, 4)
            .background(Color.accentColor.clipShape(Capsule()))
            .foregroundStyle(Color(UIColor.systemBackground))
        }
        .font(.subheadline)
        .textCase(nil)
    }
    
    private func dayHeader(_ day: Date, isFirst: Bool) -> some View {
        VStack(alignment: .leading, spacing: DayHeaderTracker.rowSpacing) {
            DayHeaderRow {
                DayTitle(title: viewModel.dayTitle(for: day))
            } accessory: {
                if isFirst {
                    filterMenu
                }
            }
            .onGeometryChange(for: CGRect.self) { proxy in
                CGRect(
                    x: proxy.frame(in: .named(DayHeaderTracker.coordinateSpace)).minX,
                    y: proxy.frame(in: .global).minY,
                    width: proxy.size.width,
                    height: proxy.size.height
                )
            } action: { frame in
                dayHeaderTracker.headerMoved(for: day, to: frame)
            }
            .modifier(DayVisibilityReporter { id in
                dayHeaderTracker.headerAppeared(for: day, id: id)
            } onDisappear: { id in
                dayHeaderTracker.headerDisappeared(for: day, id: id)
            })
            
            if isFirst, isFiltered {
                selectedFilterLabel
            }
        }
        .modifier(HiddenWhenSticky(day: day, isFirst: isFirst, isFiltered: isFiltered, tracker: dayHeaderTracker))
    }
    
    private func rowVisibilityReporter(for day: Date) -> DayVisibilityReporter {
        DayVisibilityReporter { id in
            dayHeaderTracker.rowAppeared(for: day, id: id)
        } onDisappear: { id in
            dayHeaderTracker.rowDisappeared(id: id)
        }
    }
    
    @ViewBuilder
    private var deliveryLog: some View {
        let logDays = viewModel.logDays
        
        if logDays.isEmpty {
            Section {
                EmptyView()
            } header: {
                VStack(alignment: .leading, spacing: DayHeaderTracker.rowSpacing) {
                    DayHeaderRow {
                        DayTitle(title: viewModel.dayTitle(for: Date()))
                    } accessory: {
                        filterMenu
                    }
                    
                    if isFiltered {
                        selectedFilterLabel
                    }
                }
            }
        }
        
        ForEach(logDays) { day in
            Section {
                ForEach(day.displays) { displayEvent in
                    switch displayEvent {
                    case .title(_, let title):
                        Text(title)
                            .padding(.vertical)
                            .frame(maxWidth: .infinity)
                            .background(Color(UIColor.systemGray5))
                            .modifier(rowVisibilityReporter(for: day.startOfDay))
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets())
                    case .event(let event):
                        ZStack {
                            InsulinDeliveryLogEventRow(event: event)
                            
                            if case let .pumpEvent(pumpEventType, doseEntry) = event.type, let doseEntry {
                                NavigationLink {
                                    InsulinDeliveryEventDetailsView(pumpEventType: pumpEventType, doseEntry: doseEntry, onTapGesture: onTapGesture)
                                } label: {
                                    EmptyView()
                                }
                                .opacity(0)
                            }
                        }
                        .modifier(rowVisibilityReporter(for: day.startOfDay))
                    }
                }
                .alignmentGuide(.listRowSeparatorLeading) { _ in
                    return 0
                }
            } header: {
                dayHeader(day.startOfDay, isFirst: day.id == logDays.first?.id)
            }
        }
    }
    
    var body: some View {
        List {
            switch viewModel.state {
            case .loading:
                ActivityIndicator(isAnimating: .constant(true), style: .default)
                    .frame(maxWidth: .infinity)
            case .fetched(let data), .refreshing(let data):
                Section {
                    InsulinDeliveryOverview(
                        state: data.insulinDeliveryState,
                        time: data.insulinDeliveryStateUpdatedDate,
                        currentBasalRate: data.currentBasalRate,
                        lastAutoBolus: data.lastAutoBolus
                    )
                }
                
                Section {
                    totalInsulinDeliveredLabel(from: data.totalInsulinDelivered)
                }
            }
            
            deliveryLog
        }
        .refreshable {
            await viewModel.fetchData()
        }
        .coordinateSpace(.named(DayHeaderTracker.coordinateSpace))
        .overlay(alignment: .top) {
            StickyDayHeader(days: viewModel.logDays.map(\.startOfDay), tracker: dayHeaderTracker, isFiltered: isFiltered, dayTitle: viewModel.dayTitle) {
                filterMenu
            } selectedFilter: {
                selectedFilterLabel
            }
        }
    }
}

@MainActor
@Observable
private final class DayHeaderTracker {
    struct StickyLayout {
        struct Title: Identifiable {
            let day: Date
            let offset: CGFloat
            let opacity: Double
            
            var id: Date {
                day
            }
        }
        
        let titles: [Title]
        let rowHeight: CGFloat
        let contentOffset: CGFloat
        let barOpacity: Double
        let horizontalInset: CGFloat
    }
    
    static let coordinateSpace = "InsulinDeliveryLog"
    static let topPadding: CGFloat = 8
    static let bottomPadding: CGFloat = 12
    static let rowSpacing: CGFloat = 12
    
    private var headerFrames: [Date: CGRect] = [:]
    private var visibleHeaders: [Date: UUID] = [:]
    private var visibleRows: [UUID: Date] = [:]
    private var lastHeaderFrame: CGRect?
    private var top: CGFloat = 0
    private var barHeight: CGFloat = 0
    
    func topMoved(to top: CGFloat) {
        self.top = top
    }
    
    func barResized(to height: CGFloat) {
        barHeight = height
    }
    
    func headerMoved(for day: Date, to frame: CGRect) {
        headerFrames[day] = frame
        lastHeaderFrame = frame
    }
    
    func headerAppeared(for day: Date, id: UUID) {
        visibleHeaders[day] = id
    }
    
    func headerDisappeared(for day: Date, id: UUID) {
        guard visibleHeaders[day] == id else { return }
        
        visibleHeaders[day] = nil
    }
    
    func rowAppeared(for day: Date, id: UUID) {
        visibleRows[id] = day
    }
    
    func rowDisappeared(id: UUID) {
        visibleRows[id] = nil
    }
    
    private func headerFrame(for day: Date) -> CGRect? {
        if visibleHeaders[day] != nil {
            return headerFrames[day]
        }
        
        let isAboveVisibleContent = visibleRows.values.contains { $0 <= day } || visibleHeaders.keys.contains { $0 < day }
        guard isAboveVisibleContent, let lastHeaderFrame else { return nil }
        
        return CGRect(x: lastHeaderFrame.minX, y: top - 10_000, width: lastHeaderFrame.width, height: lastHeaderFrame.height)
    }
    
    func isSticky(_ day: Date, isFirst: Bool) -> Bool {
        guard let frame = headerFrame(for: day) else { return false }
        
        return frame.minY - top <= stickyThreshold(for: frame, isFirst: isFirst)
    }
    
    func stickyLayout(for days: [Date], isFiltered: Bool) -> StickyLayout? {
        let stickyDays = days.filter { isSticky($0, isFirst: $0 == days.first) }
        guard let day = stickyDays.last, let frame = headerFrame(for: day) else { return nil }
        
        let isFirst = day == days.first
        let threshold = stickyThreshold(for: frame, isFirst: isFirst)
        let y = frame.minY - top
        let progress = min(1, (threshold - y) / (threshold - Self.topPadding))
        let titleTravel = frame.height + Self.bottomPadding
        let previousDay = stickyDays.dropLast().last
        var titles: [StickyLayout.Title]
        
        if isFiltered {
            let isBehindBar = isFirst || y + frame.height <= threshold
            titles = [StickyLayout.Title(day: isBehindBar ? day : previousDay ?? day, offset: 0, opacity: 1)]
        } else {
            titles = [StickyLayout.Title(day: day, offset: isFirst ? 0 : titleTravel * (1 - progress), opacity: 1)]
        }
        
        if !isFiltered, let previousDay, progress < 1 {
            titles.append(StickyLayout.Title(day: previousDay, offset: -titleTravel * progress, opacity: 1 - progress))
        }
        
        return StickyLayout(
            titles: titles,
            rowHeight: frame.height,
            contentOffset: isFirst ? max(0, y - Self.topPadding) : 0,
            barOpacity: isFirst ? progress : 1,
            horizontalInset: frame.minX
        )
    }
    
    private func stickyThreshold(for frame: CGRect, isFirst: Bool) -> CGFloat {
        let rowThreshold = frame.height + Self.topPadding + Self.bottomPadding
        return isFirst ? rowThreshold : max(rowThreshold, barHeight)
    }
}

private struct DayVisibilityReporter: ViewModifier {
    @State private var id = UUID()
    
    let onAppear: (UUID) -> Void
    let onDisappear: (UUID) -> Void
    
    func body(content: Content) -> some View {
        content
            .onAppear { onAppear(id) }
            .onDisappear { onDisappear(id) }
    }
}

private struct DayTitle: View {
    let title: String
    
    var body: some View {
        Text(title)
            .font(.headline.weight(.semibold))
            .foregroundStyle(Color(UIColor.label))
            .textCase(nil)
    }
}

private struct DayHeaderRow<Title: View, Accessory: View>: View {
    @ViewBuilder let title: Title
    @ViewBuilder let accessory: Accessory
    
    var body: some View {
        HStack(spacing: 8) {
            title
                .frame(maxWidth: .infinity, alignment: .leading)
            
            accessory
        }
    }
}

private struct HiddenWhenSticky: ViewModifier {
    let day: Date
    let isFirst: Bool
    let isFiltered: Bool
    let tracker: DayHeaderTracker
    
    func body(content: Content) -> some View {
        content.opacity((isFirst || !isFiltered) && tracker.isSticky(day, isFirst: isFirst) ? 0 : 1)
    }
}

private struct StickyDayHeader<FilterMenu: View, SelectedFilter: View>: View {
    let days: [Date]
    let tracker: DayHeaderTracker
    let isFiltered: Bool
    let dayTitle: (Date) -> String
    @ViewBuilder let filterMenu: FilterMenu
    @ViewBuilder let selectedFilter: SelectedFilter
    
    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
                .frame(height: 0)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .global).minY
                } action: { top in
                    tracker.topMoved(to: top)
                }
            
            if let layout = tracker.stickyLayout(for: days, isFiltered: isFiltered) {
                VStack(alignment: .leading, spacing: DayHeaderTracker.rowSpacing) {
                    DayHeaderRow {
                        ZStack(alignment: .leading) {
                            ForEach(layout.titles) { title in
                                DayTitle(title: dayTitle(title.day))
                                    .offset(y: title.offset)
                                    .opacity(title.opacity)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .animation(.default, value: isFiltered ? layout.titles.first?.day : nil)
                    } accessory: {
                        filterMenu
                    }
                    .frame(height: layout.rowHeight)
                    
                    if isFiltered {
                        selectedFilter
                    }
                }
                .padding(.horizontal, layout.horizontalInset)
                .padding(.top, DayHeaderTracker.topPadding)
                .padding(.bottom, DayHeaderTracker.bottomPadding)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    tracker.barResized(to: height)
                }
                .offset(y: layout.contentOffset)
                .background(.bar.opacity(layout.barOpacity))
            }
        }
    }
}
