//
//  GlucoseOpenGaugeView.swift
//  WatchApp Extension
//
//  Created by Cameron Ingham on 12/17/26.
//  Copyright © 2026 LoopKit Authors. All rights reserved.
//

import ClockKit
import SwiftUI

/// The glucose gauge shown by the graphic circular, bezel and extra large complications:
/// an open ring in the loop status color, the glucose value in the middle and the trend in the gap.
///
/// This replaces ClockKit's `CLKComplicationTemplateGraphicCircularOpenGaugeSimpleText`, which
/// draws its center text at a fixed size and truncates anything wider than a three-digit value,
/// so "LOW" and "HIGH" appeared as "LO…" and "HI…" (LOOP-4937). Here the center text shrinks to fit.
struct GlucoseOpenGaugeView: View {
    let centerText: String
    let bottomText: String
    let gaugeColor: Color
    let accessibilityLabel: String

    // Proportions of the diameter, measured from ClockKit's open gauge on a 40 mm watch.
    private let gapFraction: CGFloat = 0.25
    private let lineWidthRatio: CGFloat = 0.1
    private let centerFontRatio: CGFloat = 0.32
    private let centerTextWidthRatio: CGFloat = 0.66
    private let bottomFontRatio: CGFloat = 0.22
    private let bottomTextOffsetRatio: CGFloat = 0.3

    var body: some View {
        GeometryReader { geometry in
            let diameter = min(geometry.size.width, geometry.size.height)
            let lineWidth = diameter * lineWidthRatio

            ZStack {
                Circle()
                    .inset(by: lineWidth / 2)
                    .trim(from: gapFraction / 2, to: 1 - gapFraction / 2)
                    .rotation(.degrees(90))
                    .stroke(gaugeColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .complicationForeground()

                Text(centerText)
                    .font(.system(size: diameter * centerFontRatio, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(width: diameter * centerTextWidthRatio)

                Text(bottomText)
                    .font(.system(size: diameter * bottomFontRatio, weight: .semibold, design: .rounded))
                    .offset(y: diameter * bottomTextOffsetRatio)
            }
            .foregroundStyle(.white) // Matches ClockKit's text; complications don't default to white.
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }
}
