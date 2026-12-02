//
//  JarvisView.swift
//  MyJarvis
//
//  Created by Sanghyeon Jung on 12/2/26.
//

import SwiftUI

// 자비스 화면 색
private let jarvisCyan = Color(red: 0.31, green: 0.88, blue: 1.0)
private let dimCyan = Color(red: 0.18, green: 0.54, blue: 0.64)

// 자비스 전체 화면
struct JarvisView: View {
    let state: JarvisState
    let onClose: () -> Void

    var body: some View {
        ZStack {
            // 배경: 가운데 위쪽이 살짝 밝은 검정
            RadialGradient(
                colors: [Color(red: 0.02, green: 0.13, blue: 0.17), Color(red: 0.01, green: 0.03, blue: 0.05), .black],
                center: UnitPoint(x: 0.5, y: 0.38),
                startRadius: 0,
                endRadius: 900
            )
            .ignoresSafeArea()

            // 위쪽 구석 글자
            VStack {
                HStack {
                    Text("J.A.R.V.I.S // ONLINE")
                    Spacer()
                    TimelineView(.everyMinute) { context in
                        Text(context.date, format: .dateTime.year().month(.twoDigits).day(.twoDigits).weekday(.abbreviated).hour().minute())
                    }
                }
                .font(.system(size: 13, design: .monospaced))
                .tracking(2)
                .foregroundStyle(dimCyan)
                .padding(.horizontal, 40)
                .padding(.top, 34)
                Spacer()
            }

            // 가운데: 리액터 + 글자
            VStack(spacing: 0) {
                ReactorView()
                    .frame(width: 320, height: 320)
                    .padding(.top, 200)

                Text(state.status)
                    .font(.system(size: 15, weight: .medium, design: .monospaced))
                    .tracking(6)
                    .foregroundStyle(jarvisCyan)
                    .padding(.top, 44)

                if !state.question.isEmpty {
                    Text("“\(state.question)”")
                        .font(.system(size: 26))
                        .foregroundStyle(jarvisCyan.opacity(0.85))
                        .padding(.top, 22)
                }

                if !state.answer.isEmpty {
                    Text(state.answer)
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(.white.opacity(0.92))
                        .multilineTextAlignment(.center)
                        .lineSpacing(10)
                        .frame(maxWidth: 860)
                        .padding(.top, 26)
                }
                WaveformView(level: state.micLevel)
                    .padding(.top, 40)

                Spacer()

                Text("“가봐” 또는 Esc로 닫기")
                    .font(.system(size: 14))
                    .foregroundStyle(dimCyan.opacity(0.7))
                    .padding(.bottom, 34)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onClose() }
    }
}

// 가운데 동심원 코어
struct ReactorView: View {
    @State private var spin = false

    var body: some View {
        ZStack {
            // 가장 바깥 짧은 눈금 60개 (3단계에서 자비스 목소리에 반응)
            ForEach(0..<60, id: \.self) { i in
                Capsule()
                    .fill(jarvisCyan.opacity(0.6))
                    .frame(width: 2, height: i % 5 == 0 ? 12 : 6)
                    .offset(y: -160)
                    .rotationEffect(.degrees(Double(i) * 6))
            }

            // 점선 링
            Circle()
                .stroke(jarvisCyan.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .padding(14)

            // 바깥 회전 호
            Circle()
                .trim(from: 0, to: 0.35)
                .stroke(jarvisCyan, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .shadow(color: jarvisCyan, radius: 8)
                .padding(36)
                .rotationEffect(.degrees(spin ? 360 : 0))

            // 가는 링
            Circle()
                .stroke(jarvisCyan.opacity(0.4), lineWidth: 1)
                .padding(62)

            // 안쪽 반대 방향 회전 호
            Circle()
                .trim(from: 0, to: 0.3)
                .stroke(jarvisCyan, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .shadow(color: jarvisCyan, radius: 10)
                .padding(84)
                .rotationEffect(.degrees(spin ? -360 : 0))

            // 빛나는 코어
            Circle()
                .fill(
                    RadialGradient(
                        colors: [.white, Color(red: 0.62, green: 0.95, blue: 1.0), Color(red: 0.13, green: 0.72, blue: 0.88), .clear],
                        center: .center,
                        startRadius: 0,
                        endRadius: 46
                    )
                )
                .frame(width: 92, height: 92)
                .shadow(color: jarvisCyan.opacity(0.6), radius: 30)
        }
        .onAppear {
            withAnimation(.linear(duration: 12).repeatForever(autoreverses: false)) {
                spin = true
            }
        }
    }
}

// 아래 파형 (내 목소리 크기에 반응)
struct WaveformView: View {
    let level: Double  // 0~1
    private let barCount = 20

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<barCount, id: \.self) { i in
                // 가운데가 높고 양끝이 낮게 + 막대마다 조금씩 다르게
                let center = 1 - abs(Double(i) - Double(barCount - 1) / 2) / (Double(barCount) / 2)
                let jitter = Double.random(in: 0.5...1.0)
                Capsule()
                    .fill(jarvisCyan)
                    .shadow(color: jarvisCyan, radius: 6)
                    .frame(width: 5, height: 6 + 40 * level * (0.3 + 0.7 * center) * jitter)
            }
        }
        .frame(height: 50)
        .animation(.easeOut(duration: 0.12), value: level)
    }
}
