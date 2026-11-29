import SwiftUI
import PhotosUI

/// Add gifts from an order email — the web's openOrderRead /
/// readOrderPhoto / saveOrderRead. One screenshot of an order
/// confirmation (or the "your order shipped" email) is read by
/// the same read-gift door in its order mode into the order's
/// facts plus EVERY item on it. An order never says which item
/// is for which person, so every line gets its own person picker
/// on the review screen — one order can spread across the whole
/// family. Nothing is saved by the read: the person checks every
/// line, then Save writes through the same mutate funnel as
/// every other save. Each new gift lands as "purchased" with the
/// order's date, carrier and tracking. A line that is already on
/// that person's list is never doubled: when this read carries
/// tracking the gift does not have yet, Save adds the tracking to
/// the gift already there (that is how the shipping email lands);
/// otherwise the line is counted as already filed and left alone.
/// A quantity of 2 or more becomes that many lines, so each copy
/// can go to a different person. The email screenshot itself is
/// kept on the FIRST gift this save creates, in its gift photo
/// slot and marked in its note, so the order can be looked at
/// again. A read that fails or finds nothing never blocks
/// anything: the facts and lines can be typed in by hand, and the
/// photo can be sent to Mary through the feedback door.
///
/// The reader never returns street addresses or recipient names
/// in this mode, and this screen has no field for either.
struct OrderReadView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var giftStore: GiftListStore
    @Environment(\.dismiss) private var dismiss

    var defaultPersonID: String? = nil

    private struct OrderRow: Identifiable {
        let id = UUID()
        var name = ""
        var priceText = ""
        var personID = ""
        var unsure = false
    }

    @State private var store = ""
    @State private var orderNumber = ""
    @State private var orderDate = Date()
    @State private var occasion = "Christmas"
    @State private var carrier = ""
    @State private var tracking = ""
    @State private var rows: [OrderRow] = []
    @State private var showReview = false
    @State private var photoData: Data?
    @State private var readItem: PhotosPickerItem?
    @State private var isReading = false
    @State private var note = "Screenshot the whole email — the order confirmation or the shipping one — and pick it here. I'll read every gift on it, then you pick who each one is for before anything is saved."
    @State private var error: String?
    @State private var isSaving = false
    @State private var showFeedback = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("📧 Add from an order email")
                            .font(.headline)
                            .foregroundStyle(Theme.brown)
                        Text("Screenshot the order confirmation email — or the \u{201C}your order shipped\u{201D} one — and Gift Keeper reads every gift on it. An order doesn't say who each gift is for, so you pick the person for each one. Nothing is saved by the read: you check everything, then tap Save. Each gift lands as Purchased, and tracking rides along when the email shows it — read a shipping email for a gift already on the list and Save just adds the tracking to it.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        PhotosPicker(selection: $readItem, matching: .images, photoLibrary: .shared()) {
                            HStack {
                                if isReading { ProgressView() }
                                Text(isReading ? "Reading…" : "📧 Take or pick the email screenshot")
                                    .fontWeight(.semibold)
                            }
                        }
                        .disabled(isReading)
                        Text(note)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let photoData, let image = UIImage(data: photoData) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 200)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        if photoData != nil {
                            Button("Can't read it? Send this photo to Mary") {
                                showFeedback = true
                            }
                            .font(.subheadline)
                        }
                        if !showReview {
                            Button("Or type the order in by hand") {
                                showReview = true
                            }
                            .font(.subheadline)
                        }
                    }
                    .padding(.vertical, 4)
                }
                if giftStore.visiblePeople.isEmpty {
                    Section {
                        Text("Add the person first — then their gifts have a home.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                if showReview {
                    Section(header: Text("Check the order")) {
                        LabeledContent("Store") {
                            TextField("Amazon, Walmart, Etsy…", text: $store)
                                .multilineTextAlignment(.trailing)
                        }
                        if !orderNumber.isEmpty {
                            LabeledContent("Order #") {
                                Text(orderNumber)
                            }
                        }
                        DatePicker("Order date", selection: $orderDate, displayedComponents: .date)
                        Picker("Occasion (the same for all of them)", selection: $occasion) {
                            ForEach(occasionOptions, id: \.self) { option in
                                Text(option.isEmpty ? "Any occasion" : option).tag(option)
                            }
                        }
                        Picker("Carrier", selection: $carrier) {
                            ForEach(carrierOptions, id: \.self) { option in
                                Text(option.isEmpty ? "Not being shipped" : option).tag(option)
                            }
                        }
                        LabeledContent("Tracking number") {
                            TextField("From the shipping email", text: $tracking)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    Section(header: Text("The gifts")) {
                        Text("Pick who each gift is for, fix any price, tap ✕ to drop a line. A gift already on that person's list is never doubled — Save adds this tracking to it instead.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach($rows) { $row in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .top, spacing: 8) {
                                    TextField("What is the gift?", text: $row.name)
                                    Button {
                                        rows.removeAll { $0.id == row.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                HStack(spacing: 8) {
                                    HStack(spacing: 2) {
                                        Text("$").foregroundStyle(.secondary)
                                        TextField("Price", text: $row.priceText)
                                            .keyboardType(.decimalPad)
                                            .frame(width: 80)
                                    }
                                    Picker("", selection: $row.personID) {
                                        Text("Who is it for?").tag("")
                                        ForEach(giftStore.visiblePeople) { person in
                                            Text(person.displayName).tag(person.id)
                                        }
                                    }
                                    .labelsHidden()
                                }
                                if row.unsure {
                                    Text("⚠ I wasn't sure about this line — check it against the email.")
                                        .font(.caption)
                                        .foregroundStyle(Theme.amber)
                                }
                                let matchNote = matchText(personID: row.personID, name: row.name)
                                if !matchNote.isEmpty {
                                    Text(matchNote)
                                        .font(.caption)
                                        .foregroundStyle(Theme.amber)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        Button("＋ Add another item") {
                            rows.append(OrderRow(personID: defaultRowPersonID))
                        }
                    }
                }
                if let error {
                    Section {
                        Text(error).foregroundStyle(.red).font(.subheadline)
                    }
                }
                if giftStore.saveState == .failed {
                    Section {
                        Text("Couldn't save to your account — check your connection and try again.")
                            .foregroundStyle(.red)
                            .font(.subheadline)
                    }
                }
                if showReview {
                    Section {
                        Button {
                            Task { await save() }
                        } label: {
                            HStack {
                                Spacer()
                                if isSaving { ProgressView() }
                                Text(saveLabel).fontWeight(.semibold)
                                Spacer()
                            }
                        }
                        .disabled(isSaving)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.page)
            .navigationTitle("Order email")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onChange(of: readItem) { newItem in
                guard let newItem else { return }
                Task { await loadAndRead(newItem) }
            }
            .sheet(isPresented: $showFeedback) {
                FeedbackView(
                    initialMessage: "Gift Keeper couldn't read this order email screenshot — could you look at it for me?",
                    initialPhotoData: photoData)
            }
        }
    }

    // MARK: - Pickers' options (the web's fill*Select rules)

    /// The person whose page you came from, when they can still
    /// take gifts — the web's odDefaultPersonId (an archived
    /// person is never the default). New lines start out theirs.
    private var defaultRowPersonID: String {
        guard let defaultPersonID,
              giftStore.visiblePeople.contains(where: { $0.id == defaultPersonID }) else { return "" }
        return defaultPersonID
    }

    /// Holidays only: one order's gifts can go to different
    /// people, each with their own occasions, so the shared
    /// picker offers "Any occasion" plus the holidays and
    /// defaults to Christmas. An unknown current value is kept.
    private var occasionOptions: [String] {
        var options: [String] = [""]
        for holiday in GiftStateKit.holidays where !options.contains(holiday.label) {
            options.append(holiday.label)
        }
        if !occasion.isEmpty && !options.contains(occasion) {
            options.insert(occasion, at: 1)
        }
        return options
    }

    /// The web's CARRIERS, with a read carrier the list doesn't
    /// know spliced in rather than dropped.
    private var carrierOptions: [String] {
        var options = GiftListConstants.carriers
        if !carrier.isEmpty && !options.contains(carrier) {
            options.insert(carrier, at: 1)
        }
        return options
    }

    private var saveLabel: String {
        let ready = rows.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty && !$0.personID.isEmpty }.count
        let need = rows.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty && $0.personID.isEmpty }.count
        return "Save \(ready) gift\(ready == 1 ? "" : "s")" + (need > 0 ? " — \(need) still needs a person" : "")
    }

    // MARK: - Already-on-the-list matching (the web's orderMatchFor / odMatchText)

    /// A gift counts as the same gift when it sits on the same
    /// person's list under the same name key — the web's
    /// giftNameKey on both sides. Every gift counts, archived
    /// ones too, exactly as the web's state.gifts scan does.
    private func matchGift(personID: String, name: String) -> GiftEntry? {
        guard !personID.isEmpty else { return nil }
        let key = GiftStateKit.giftNameKey(name)
        guard !key.isEmpty else { return nil }
        return (giftStore.list?.gifts ?? []).first {
            $0.personId == personID && GiftStateKit.giftNameKey($0.name ?? "") == key
        }
    }

    private func matchText(personID: String, name: String) -> String {
        guard let match = matchGift(personID: personID, name: name) else { return "" }
        let who = giftStore.person(id: personID)?.displayName.split(separator: " ").first.map(String.init) ?? "their"
        let trimmedTracking = tracking.trimmingCharacters(in: .whitespaces)
        if !trimmedTracking.isEmpty && (match.trackingNumber ?? "").isEmpty {
            return "Already on \(who)'s list — Save adds this tracking to it."
        }
        return "Already on \(who)'s list — Save won't make a second one."
    }

    // MARK: - The read (the web's readOrderPhoto / applyOrderRead)

    private func loadAndRead(_ item: PhotosPickerItem) async {
        isReading = true
        note = "Reading your screenshot…"
        defer { isReading = false }
        guard let raw = try? await item.loadTransferable(type: Data.self) else {
            photoData = nil
            showReview = true
            note = "That photo could not be opened — you can still type the order in below."
            return
        }
        let prepared = GiftPhoto.preparedJPEG(from: raw)
        photoData = prepared
        guard let token = await session.validAccessToken() else {
            note = "Your sign-in expired. Please sign out and sign in again."
            return
        }
        do {
            let rd = try await GiftWriteService.readOrder(accessToken: token, imageData: prepared, mimeType: "image/jpeg")
            let items = rd.items ?? []
            if items.isEmpty && (rd.trackingNumber ?? "").isEmpty {
                // Nothing readable as an order: the screenshot
                // stays on screen, the review opens empty so the
                // order can be typed in by hand, and the
                // send-to-Mary door is shown.
                rows = []
                orderDate = Date()
                showReview = true
                note = "I couldn't read any gifts from that screenshot — it's shown above so you can type the order in with ＋ Add another item, and the Send this photo to Mary button is right here if you'd like her eyes on it instead."
                return
            }
            applyOrderRead(rd)
        } catch {
            // A failed read never blocks the order: the screenshot
            // is shown, the order can be typed in by hand, and the
            // photo can be sent to Mary.
            showReview = true
            note = "That read didn't go through — the reader may be busy, or the photo may not have loaded. You can type the order in with ＋ Add another item, or send the photo to Mary."
        }
    }

    private func applyOrderRead(_ rd: OrderRead) {
        store = rd.store ?? ""
        orderNumber = rd.orderNumber ?? ""
        orderDate = GiftStateKit.parseDay(rd.orderDate) ?? Date()
        carrier = rd.carrier ?? ""
        tracking = rd.trackingNumber ?? ""
        var newRows: [OrderRow] = []
        var nUnsure = 0
        var capped = false
        for item in rd.items ?? [] {
            if item.unsure == true { nUnsure += 1 }
            var qty = 1
            if let rawQty = item.qty, rawQty > 0 { qty = Int(rawQty) }
            if qty > 5 { qty = 5; capped = true }
            for _ in 0..<qty {
                newRows.append(OrderRow(
                    name: item.name ?? "",
                    priceText: item.price ?? "",
                    personID: defaultRowPersonID,
                    unsure: item.unsure == true))
            }
        }
        rows = newRows
        showReview = true
        // The web's orderReadSummaryText, in its shape.
        var text = "📧 Read from your screenshot" + (rd.cached == true ? " (this photo was read before, so this one was free)" : "") + " — nothing is saved yet."
        text += " I found \(newRows.count) gift\(newRows.count == 1 ? "" : "s") on the order."
        if nUnsure > 0 {
            text += " \(nUnsure) line\(nUnsure == 1 ? " wasn't" : "s weren't") fully clear — marked ⚠ below, so check those against the email."
        }
        if capped {
            text += " One item had more than 5 in the order, so I made 5 lines for it — add more with ＋ Add another item if you need them."
        }
        text += " Pick who each gift is for, check the prices, then tap Save."
        note = text
    }

    // MARK: - Save (the web's saveOrderRead)

    private func save() async {
        let named = rows.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !named.isEmpty else {
            error = "Add at least one gift first — type a line, or load a screenshot."
            return
        }
        let need = named.filter { $0.personID.isEmpty }.count
        guard need == 0 else {
            error = "Pick who each gift is for — \(need) line\(need == 1 ? " still needs" : "s still need") a person."
            return
        }
        let badPrice = named.contains { row in
            let text = row.priceText.trimmingCharacters(in: .whitespaces)
            return !text.isEmpty && Double(text) == nil
        }
        guard !badPrice else {
            error = "One of the prices isn't a number — check it looks like 24.50."
            return
        }
        error = nil
        isSaving = true
        defer { isSaving = false }

        let storeName = store.trimmingCharacters(in: .whitespaces)
        let ideaBase = storeName.isEmpty ? "Ordered online" : "Ordered from \(storeName)"
        let trimmedTracking = tracking.trimmingCharacters(in: .whitespaces)
        let occ = occasion.isEmpty ? "Any occasion" : occasion
        let dateText = GiftStateKit.isoString(orderDate)
        let photoURL = photoData.map { GiftPhoto.dataURL(fromJPEG: $0) }

        // The web's split: lines already on the person's list
        // (tracking update or already filed) vs lines to create.
        var updatesById: [String: (carrier: String, trackingNumber: String)] = [:]
        var creates: [OrderRow] = []
        for row in named {
            let name = row.name.trimmingCharacters(in: .whitespaces)
            if let match = matchGift(personID: row.personID, name: name) {
                if !trimmedTracking.isEmpty && (match.trackingNumber ?? "").isEmpty {
                    updatesById[match.id] = (carrier: carrier.isEmpty ? (match.carrier ?? "") : carrier,
                                             trackingNumber: trimmedTracking)
                }
                continue
            }
            creates.append(row)
        }

        let base = GiftStateKit.nowMillis()
        var made: [GiftStateKit.Dict] = []
        var photoUsed = false
        for (index, row) in creates.enumerated() {
            var idea = ideaBase
            var photo: Any = NSNull()
            if !photoUsed, let photoURL {
                photo = photoURL
                idea = idea + " (order email photo)"
                photoUsed = true
            }
            var gift: GiftStateKit.Dict = [:]
            gift["id"] = "g-\(base + index)"
            gift["trackingStatus"] = ""
            gift["trackingUpdatedAt"] = ""
            gift["personId"] = row.personID
            gift["name"] = row.name.trimmingCharacters(in: .whitespaces)
            gift["idea"] = idea
            gift["price"] = Double(row.priceText.trimmingCharacters(in: .whitespaces)) ?? 0
            gift["boughtOn"] = dateText
            gift["occasionLabel"] = occ
            gift["hidingPlace"] = "Not hidden yet"
            gift["status"] = "purchased"
            gift["photo"] = photo
            gift["shippingPhoto"] = NSNull()
            gift["carrier"] = carrier
            gift["trackingNumber"] = trimmedTracking
            made.append(gift)
        }

        let updates = updatesById
        await giftStore.mutate(session: session) { state in
            var gifts = GiftStateKit.dicts(state["gifts"])
            for index in gifts.indices {
                let gid = GiftStateKit.str(gifts[index]["id"])
                if let update = updates[gid] {
                    gifts[index]["carrier"] = update.carrier
                    gifts[index]["trackingNumber"] = update.trackingNumber
                }
            }
            state["gifts"] = made + gifts
        }
        if giftStore.saveState != .failed {
            dismiss()
        }
    }
}
