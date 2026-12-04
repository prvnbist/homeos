import HomeOSCore
import SwiftUI

/// Logs a one-off job: date, amount and note. Writes a `job` entry (random id) and its
/// `job_payment` ledger row from the chosen account; the job counts as paid when logged.
struct LogJobSheet: View {
    let entity: EntityRecord
    /// The day the date field starts on (the calendar's tapped day); today if nil.
    var startDate: LocalDate? = nil
    var onLogged: () -> Void = {}

    @Environment(HouseholdSession.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var date = LocalDate.today()
    @State private var amountText = ""
    @State private var note = ""
    @State private var accountId: UUID?
    @State private var saving = false

    private var amount: Int64? {
        DecimalInput.paise(amountText).flatMap { $0 > 0 ? $0 : nil }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LocalDatePicker(title: "Date", date: $date, range: LocalDate.today().adding(days: -365)...LocalDate.today())
                    HStack {
                        Text("₹")
                        TextField("Amount", text: $amountText)
                            .keyboardType(.decimalPad)
                            .accessibilityIdentifier("job.amount")
                    }
                    TextField("What was done, e.g. fixed kitchen tap", text: $note, axis: .vertical)
                        .accessibilityIdentifier("job.note")
                }

                Section {
                    if session.accounts.usable.isEmpty {
                        if session.accounts.accounts.isFirstLoad {
                            ProgressView()
                        } else {
                            Button("Add a Cash account") { Task { await addCash() } }
                                .requiresConnection()
                        }
                    } else {
                        Picker("Paid from", selection: $accountId) {
                            ForEach(session.accounts.usable) { Text($0.name).tag(Optional($0.id)) }
                        }
                        .accessibilityIdentifier("job.account")
                    }
                } header: {
                    Text("Payment")
                } footer: {
                    Text("Paid by \(session.member.displayName). The job is marked paid when logged.")
                }
            }
            .navigationTitle("Log a job · \(entity.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView()
                    } else {
                        Button("Save") { Task { await save() } }
                            .disabled(amount == nil || accountId == nil)
                            .requiresConnection()
                            .accessibilityIdentifier("job.save")
                    }
                }
            }
            .interactiveDismissDisabled(saving)
        }
        .onAppear {
            if let startDate { date = startDate }
        }
        .task {
            await session.accounts.refresh()
            pickDefaultAccount()
        }
    }

    private func pickDefaultAccount() {
        guard accountId == nil else { return }
        let usable = session.accounts.usable
        accountId = usable.first { $0.id == entity.defaultAccountId }?.id ?? usable.first?.id
    }

    private func addCash() async {
        do {
            let cash = try await session.accounts.addCash()
            accountId = cash.id
        } catch {
            app.show(error)
        }
    }

    private func save() async {
        guard let amount, let accountId else { return }
        let job = EntryBuilder.job(entity: entity, date: date, amountPaise: amount, note: note)
        let payment = EntryBuilder.jobPayment(for: job, accountId: accountId, memberId: session.member.id)
        saving = true
        defer { saving = false }
        do {
            try await session.entries.logJob(job, payment: payment)
            onLogged()
            dismiss()
        } catch {
            app.show(error)
        }
    }
}
