import SQLCore
import SwiftUI

/// Roda o código do editor num cenário (o banco original ou o de um teste), dentro de uma
/// transação desfeita no final, e mostra a saída de cada comando e o plano da última consulta.
struct TryItView: View {
    @Environment(AppModel.self) private var app
    @Bindable var session: ExerciseSession

    var body: some View {
        VStack(spacing: 0) {
            controls
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            Divider().overlay(Theme.hairline)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(note)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    output
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Picker("Cenário", selection: $session.tryScenario) {
                Text("Banco original").tag(0)
                ForEach(Array(session.exercise.tests.enumerated()), id: \.offset) { i, t in
                    if !t.setup.isEmpty { Text(t.name).tag(i + 1) }
                }
            }
            .pickerStyle(.menu)
            .fixedSize()
            .help("O cenário de um teste roda o setup dele antes do seu código")
            Toggle("Plano", isOn: $session.tryPlan)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.system(size: 12))
                .help("Mostra o EXPLAIN (ANALYZE, BUFFERS) da última consulta")
            Spacer()
            ActionBar {
                if session.trying {
                    ProgressView().controlSize(.small)
                    Button { session.stopTry() } label: { Label("Parar", systemImage: "stop.fill") }
                        .buttonStyle(.glass)
                }
                Button { session.runTry() } label: { Label("Experimentar", systemImage: "play") }
                    .buttonStyle(.glass)
                    .disabled(!app.db.isReady || session.trying)
            }
            .controlSize(.small)
        }
    }

    private var note: String {
        let tests = session.exercise.tests
        if tests.indices.contains(session.tryScenario - 1) {
            let t = tests[session.tryScenario - 1]
            return t.detail ?? "Roda o setup do teste \"\(t.name)\" e depois o seu código."
        }
        return "Roda o código do editor dentro de uma transação desfeita no final e mostra a saída de cada comando"
            + (session.tryPlan ? ", com o EXPLAIN ANALYZE da última consulta." : ".")
    }

    @ViewBuilder private var output: some View {
        if let failure = session.tryFailure {
            ErrorBox(title: "Não deu para executar", message: failure)
        } else if let run = session.tryResult {
            if run.statements.isEmpty, run.internalError == nil {
                Text("O editor está vazio.").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            } else {
                RunOutputView(run: run, maxHeight: 280)
                if let plan = run.plan {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .firstTextBaseline) {
                            LabelText("Plano da última consulta")
                            Spacer()
                            if let t = plan.executionTime {
                                Text("execução \(Numbers.ms(t))").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.secondary)
                            }
                        }
                        PlanTreeView(plan: plan)
                    }
                } else if let error = run.planError, session.tryPlan {
                    Text("Sem plano: \(error)").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
            }
        } else {
            Text(app.db.isReady ? "Aperte Experimentar para ver a saída do seu código." : "O PostgreSQL ainda está iniciando.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondary)
        }
    }
}
