//
//  QishuiAccountStore.swift
//  Sonicove
//
//  汽水音乐账号状态。会话本身由 QishuiMusicAPI 写进钥匙串（qishui.session.v1），
//  这里只负责对外暴露登录态、资料和会员信息，以及换号 / 退出时的状态同步。
//

import Combine
import Foundation
import SwiftUI

@MainActor
final class QishuiAccountStore: ObservableObject {
    static let shared = QishuiAccountStore()

    /// 登录态。汽水账号是独立体系，不参与网易云 / QQ / 酷狗 的登录判定。
    @Published private(set) var isLoggedIn = false
    @Published private(set) var nickname = ""
    @Published private(set) var avatarURL: URL?
    @Published private(set) var userID = ""
    /// 会员档位；未登录或字段缺失时为 nil，不套用网易云的会员等级。
    @Published private(set) var membershipName: String?
    @Published private(set) var profileError: String?

    private let api = QishuiMusicAPI.shared

    private init() {
        syncFromAPI()
    }

    /// 把 API 里的会话状态同步到 UI 层。
    func syncFromAPI() {
        credentials = api.credentials
        isLoggedIn = api.isLoggedIn
        nickname = api.nickname
        userID = api.userID
        avatarURL = URL(string: credentials["avatar"] ?? "")
    }

    private var credentials: [String: String] = [:]

    /// 扫码确认后调用：写会话、拉一次资料，成功后登录态才生效。
    func finishLogin(credentials newCredentials: [String: String]) async throws {
        try api.restore(newCredentials)
        syncFromAPI()
        await refreshProfile()
    }

    /// 重新拉资料与会员状态。失败不清除会话，只在 UI 上给出错误。
    func refreshProfile() async {
        guard api.isLoggedIn else { return }
        do {
            let info = try await api.profile(credentials: api.credentials)
            let name = info["nickname"] as? String ?? ""
            let avatar = (info["avatar_larger"] as? [String: Any])?["url_list"] as? [String]
                ?? (info["avatar_thumb"] as? [String: Any])?["url_list"] as? [String]
                ?? []
            if !name.isEmpty { nickname = name }
            if let first = avatar.first, let url = URL(string: first) { avatarURL = url }
            do {
                let membership = try await api.membership(credentials: api.credentials)
                membershipName = QishuiAccountStore.membershipLabel(membership)
            } catch {
                membershipName = nil
            }
            profileError = nil
        } catch {
            profileError = error.localizedDescription
        }
    }

    func logout() {
        try? api.logout()
        nickname = ""
        avatarURL = nil
        userID = ""
        membershipName = nil
        profileError = nil
        isLoggedIn = false
        syncFromAPI()
    }

    private static func membershipLabel(_ membership: MusicMembership) -> String? {
        membership.isMember ? membership.rawValue : nil
    }
}
