import SwiftUI

struct ResultView: View {
    var box: LensModel.ExplainOutcomeBox
    @State private var copied = false

    private var onDevice: Bool { box.outcome.source == .onDevice }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            sourceHeader
            if let n = box.truncatedTo {
                Text(L.t(.truncated, ["n": "\(n)"]))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            section(L.t(.translation), box.outcome.result.translatedText)
            section(L.t(.plain), box.outcome.result.explanation)
            if !box.outcome.result.terms.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.t(.terms)).font(.headline)
                    ForEach(Array(box.outcome.result.terms.enumerated()), id: \.offset) { _, t in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.term).font(.body.weight(.semibold))
                            Text(t.meaning).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            DisclosureGroup(L.t(.original)) {
                Text(box.original).font(.callout).foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }
            Button {
                copyText(box.outcome.result.translatedText + "\n\n" + box.outcome.result.explanation)
                copied = true
            } label: {
                Label(copied ? L.t(.copied) : L.t(.copy), systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
    }

    private var sourceHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(onDevice ? L.t(.sourceDevice) : L.t(.sourceCloud),
                  systemImage: onDevice ? "iphone.and.arrow.forward.inward" : "cloud")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(onDevice ? Color.green : Color.blue)
            Text(onDevice ? L.t(.sourceDeviceNote) : L.t(.sourceCloudNote))
                .font(.footnote).foregroundStyle(.secondary)
            if box.fromImage {
                Text(L.t(.ocrNote)).font(.footnote).foregroundStyle(.secondary)
            }
            Text("\(modelLabel)   \(L.t(.timing, ["s": String(format: "%.1f", box.outcome.seconds)]))")
                .font(.footnote.monospacedDigit()).foregroundStyle(.tertiary)
        }
    }

    private var modelLabel: String {
        box.outcome.model == Explainer.onDeviceModelName ? "Apple Foundation Models" : box.outcome.model
    }

    private func section(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Text(body).font(.body).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func copyText(_ s: String) {
        #if os(iOS)
        UIPasteboard.general.string = s
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
        #endif
    }
}

struct ConsentView: View {
    var info: LensModel.ConsentInfo
    var answer: (LensModel.ConsentAnswer) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L.t(.consentTitle), systemImage: "cloud").font(.headline)
            Text(info.reason).font(.callout)
            Text(L.t(.consentWhatText, ["n": "\(info.characters)"])).font(.callout).foregroundStyle(.secondary)
            if info.fromImage {
                Text(L.t(.consentImageStays)).font(.callout).foregroundStyle(.secondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { buttons }
                VStack(spacing: 10) { buttons }
            }
            .controlSize(.large)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 12).fill(.blue.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.blue.opacity(0.3)))
    }

    @ViewBuilder private var buttons: some View {
        Button { answer(.once) } label: { Text(L.t(.useCloudOnce)).lineLimit(1).fixedSize().frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent)
        Button { answer(.always) } label: { Text(L.t(.alwaysAllow)).lineLimit(1).fixedSize().frame(maxWidth: .infinity) }
            .buttonStyle(.bordered)
        Button(role: .cancel) { answer(.cancel) } label: { Text(L.t(.cancel)).lineLimit(1).fixedSize().frame(maxWidth: .infinity) }
            .buttonStyle(.bordered)
    }
}

struct SettingsView: View {
    @Bindable var model: LensModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(L.t(.setLanguage), selection: $model.targetCode) {
                        ForEach(TargetLanguage.all) { Text($0.name).tag($0.code) }
                    }
                }
                Section(L.t(.setPrivacy)) {
                    Picker(L.t(.setPrivacy), selection: $model.policy) {
                        policyRow(.deviceOnly, L.t(.privDevice), L.t(.privDeviceDesc))
                        policyRow(.ask, L.t(.privAsk), L.t(.privAskDesc))
                        policyRow(.auto, L.t(.privAuto), L.t(.privAutoDesc))
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    if model.policy == .ask && model.cloudAlwaysAllowed {
                        HStack {
                            Text(L.t(.alwaysAllowedNote)).font(.callout)
                            Spacer()
                            Button(L.t(.resetConsent)) { model.cloudAlwaysAllowed = false }
                        }
                    }
                }
                Section {
                    Text(L.t(.about)).font(.footnote).foregroundStyle(.secondary)
                    Text(L.t(.modelLine, ["m": model.runtime.cloudModel])).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(L.t(.settings))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L.t(.done)) { dismiss() } }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
    }

    private func policyRow(_ p: PrivacyPolicy, _ title: String, _ desc: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(desc).font(.footnote).foregroundStyle(.secondary)
        }
        .tag(p)
    }
}
