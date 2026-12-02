//
//  JarvisState.swift
//  MyJarvis
//
//  Created by Sanghyeon Jung on 12/2/26.
//

import Observation

// 자비스 화면에 보여줄 값들 (바뀌면 화면이 자동으로 다시 그려짐)
@MainActor
@Observable
final class JarvisState {
    var status = "네, 듣고 있어요"
    var question = ""
    var answer = ""
    var micLevel: Double = 0  // 내 목소리 크기 (0~1)

    // 새로 호출될 때 처음 상태로
    func reset() {
        status = "네, 듣고 있어요"
        question = ""
        answer = ""
    }
}
