import SwiftUI

/// One person's page: who they are (the header card), their
/// facts, their special days (with the occasion editor — the
/// web's pdOccasions rows plus its add/edit form), this year's
/// spending, and every gift for them — with the hiding place
/// shown right on the gift, because "where did I hide it?" is
/// the question this app exists to answer.
///
/// Layout (Mary's target design, 2026-11-27): clean cards. The
/// gifts are cards too, and each card's actions — Mark…, Edit
/// gift, Archive gift, Delete gift — live in its ••• menu
/// instead of a row of tiny buttons, so nothing fires from a
/// stray tap. Archive asks first, the same way Delete does.
/// One Archive row at the bottom of the gift list leads to the
/// Archived view. The person themselves can be edited,
/// archived/restored, or deleted (the web's words for what
/// deletion takes with it).
///
/// The page resolves its person LIVE from the store by id, so an
/// edit made in a sheet is on the page when the sheet closes.
struct PersonDetailView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var giftStore: GiftListStore
    @Environment(\.dismiss) private var dismiss

    let personID: String

    init(personID: String) {
        self.personID = personID
    }

    /// Compatibility with the original read-only initializer.
    init(person: GiftPerson) {
        self.personID = person.id
    }

    @State private var showEditPerson = false
    @State private var showAddGift = false
    @State private var editingGift: GiftEntry?
    @State private var showWishList = false
    @State private var showOrderRead = false
    @State private var wishText = ""
    @State private var confirmDeletePerson = false
    @State private var confirmDeleteGift: GiftEntry?
    @State private var confirmArchiveGift: GiftEntry?

    // The occasion editor (the web's occ* form).
    @State private var occLabel = ""
    @State private var occKind = "custom"
    @State private var occDate = Date()
    @State private var editingOccasionID: String?
    @State private var occError: String?

    private var person: GiftPerson? { giftStore.person(id: personID) }
    private var gifts: [GiftEntry] {
        guard let person else { return [] }
        return giftStore.gifts(for: person)
    }

    /// The web's person-page split (renderPerson): wishes —
    /// status "thinking" — live in their own Wish List & Needs
    /// card; every other gift is the gift list proper. Spent
    /// totals already leave the wishes out (GiftListStore's
    /// spent rule), the same as the web's.
    private var wishes: [GiftEntry] { gifts.filter { $0.normalizedStatus == "thinking" } }
    private var boughtGifts: [GiftEntry] { gifts.filter { $0.normalizedStatus != "thinking" } }

    var body: some View {
        Group {
            if let person {
                List {
                    headerSection(person)
                    factsSection(person)
                    occasionsSection(person)
                    spendingSection(person)
                    wishSection(person)
                    giftsSection(person)
                    manageSection(person)
                }
                .scrollContentBackground(.hidden)
                .background(Theme.page)
            } else {
                VStack(spacing: 10) {
                    Text("This person isn't on your list anymore.")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
        }
        .navigationTitle(person?.displayName ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showEditPerson) {
            if let person {
                PersonFormView(editing: person)
            }
        }
        .sheet(isPresented: $showAddGift) {
            GiftFormView(editing: nil, defaultPersonID: personID)
        }
        .sheet(item: $editingGift) { gift in
            GiftFormView(editing: gift, defaultPersonID: personID)
        }
        .sheet(isPresented: $showWishList) {
            WishListView(defaultPersonID: personID)
        }
        .sheet(isPresented: $showOrderRead) {
            OrderReadView(defaultPersonID: personID)
        }
        .confirmationDialog(deletePersonTitle, isPresented: $confirmDeletePerson, titleVisibility: .visible) {
            Button("Delete this person", role: .destructive) {
                Task { await deletePerson() }
            }
            Button("Keep them", role: .cancel) {}
        }
        .confirmationDialog(deleteGiftTitle, isPresented: Binding(
            get: { confirmDeleteGift != nil },
            set: { if !$0 { confirmDeleteGift = nil } }
        ), titleVisibility: .visible) {
            Button("Delete gift", role: .destructive) {
                if let gift = confirmDeleteGift {
                    Task { await deleteGift(gift) }
                }
                confirmDeleteGift = nil
            }
            Button("Keep it", role: .cancel) { confirmDeleteGift = nil }
        }
        .confirmationDialog(archiveGiftTitle, isPresented: Binding(
            get: { confirmArchiveGift != nil },
            set: { if !$0 { confirmArchiveGift = nil } }
        ), titleVisibility: .visible) {
            Button("Archive gift") {
                if let gift = confirmArchiveGift {
                    Task { await setGiftArchived(gift, archived: true) }
                }
                confirmArchiveGift = nil
            }
            Button("Keep it", role: .cancel) { confirmArchiveGift = nil }
        }
    }

    private var firstName: String {
        person?.displayName.split(separator: " ").first.map(String.init) ?? "them"
    }

    private var deletePersonTitle: String {
        guard let person else { return "" }
        let n = (giftStore.list?.gifts ?? []).filter { $0.personId == person.id }.count
        return "Delete \(person.displayName) for good? "
            + (n > 0
               ? "This also deletes \(n) gift\(n == 1 ? "" : "s") saved for \(person.displayName), including photos and tracking numbers."
               : "No gifts are saved for \(person.displayName).")
            + " This can't be undone."
    }

    private var deleteGiftTitle: String {
        guard let gift = confirmDeleteGift, let person else { return "" }
        return "\u{201C}\(gift.name ?? "")\u{201D} for \(person.displayName) will be removed for good. Its photos and tracking number are deleted with it. To keep it without showing it, archive it instead."
    }

    private var archiveGiftTitle: String {
        guard let gift = confirmArchiveGift, let person else { return "" }
        return "\u{201C}\(gift.name ?? "")\u{201D} will move out of \(person.displayName)'s list into Archived. Nothing is deleted — you can restore it any time."
    }

    // MARK: - Header card

    @ViewBuilder
    private func headerSection(_ person: GiftPerson) -> some View {
        Section {
            HStack(spacing: 14) {
                Circle()
                    .fill(Color(hexString: person.color) ?? Theme.orange)
                    .frame(width: 60, height: 60)
                    .overlay(
                        Text(firstInitial(person))
                            .font(.title).fontWeight(.bold)
                            .foregroundStyle(.white)
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text(person.displayName)
                        .font(.title2).fontWeight(.bold)
                    HStack(spacing: 4) {
                        Image(systemName: "gift")
                        Text(personSubtitle(person))
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.vertical, 4)
            .listRowSeparator(.hidden)
        }
    }

    private func firstInitial(_ person: GiftPerson) -> String {
        person.displayName.first.map { String($0).uppercased() } ?? "?"
    }

    private func personSubtitle(_ person: GiftPerson) -> String {
        if let relationship = person.relationship, !relationship.isEmpty { return relationship }
        return "Gift planning"
    }

    // MARK: - Facts

    @ViewBuilder
    private func factsSection(_ person: GiftPerson) -> some View {
        let rows: [(String, String)] = [
            ("Relationship", person.relationship ?? ""),
            ("Sizes", person.sizes ?? ""),
            ("Likes", person.favorites ?? ""),
            ("Hobbies", person.hobbies ?? ""),
            ("Notes", person.notes ?? ""),
        ].filter { !$0.1.isEmpty }
        if !rows.isEmpty {
            Section(header: Text("About")) {
                ForEach(rows, id: \.0) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.0)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(row.1)
                    }
                }
            }
        }
        if person.isArchived {
            Section {
                Text("\(person.displayName) is archived, so they and their gifts stay out of your lists. Their gift history is kept.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Their days (occasions, with the editor)

    @ViewBuilder
    private func occasionsSection(_ person: GiftPerson) -> some View {
        Section(header: Text("Special Days")) {
            let occasions = person.occasions ?? []
            if occasions.isEmpty {
                Text("No dates saved yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(occasions) { occasion in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            Image(systemName: occasionIcon(occasion.kind))
                                .foregroundStyle(Theme.orange)
                            Text(occasion.label ?? "")
                            Spacer()
                            Text(longDay(occasion))
                                .fontWeight(.semibold)
                        }
                        HStack(spacing: 8) {
                            Text(GiftListStore.daysLabel(daysAway(occasion)))
                                .font(.caption).fontWeight(.semibold)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Theme.soft)
                                .clipShape(Capsule())
                            Spacer()
                            Button("Edit") { beginEditOccasion(occasion) }
                                .font(.subheadline)
                            Button("Delete", role: .destructive) {
                                Task { await deleteOccasion(occasion) }
                            }
                            .font(.subheadline)
                        }
                    }
                }
            }
            // The web's add-occasion form.
            VStack(alignment: .leading, spacing: 10) {
                TextField("Occasion name (e.g. Birthday)", text: $occLabel)
                Picker("Kind", selection: $occKind) {
                    Text("Custom").tag("custom")
                    Text("Birthday").tag("birthday")
                    Text("Anniversary").tag("anniversary")
                    Text("Holiday").tag("holiday")
                }
                .pickerStyle(.segmented)
                DatePicker("Date", selection: $occDate, displayedComponents: .date)
                Menu("Pick a holiday…") {
                    ForEach(GiftStateKit.holidays, id: \.label) { holiday in
                        Button(holiday.label) {
                            occLabel = holiday.label
                            occKind = "holiday"
                            var components = DateComponents()
                            components.year = Calendar.current.component(.year, from: Date())
                            components.month = holiday.month
                            components.day = holiday.day
                            occDate = Calendar.current.date(from: components) ?? occDate
                        }
                    }
                }
                .font(.subheadline)
                if let occError {
                    Text(occError).font(.caption).foregroundStyle(.red)
                }
                Button(editingOccasionID == nil ? "Save occasion" : "Save occasion") {
                    Task { await saveOccasion() }
                }
                .fontWeight(.semibold)
                if editingOccasionID != nil {
                    Button("Stop editing") {
                        editingOccasionID = nil
                        occLabel = ""
                    }
                    .font(.subheadline)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func occasionIcon(_ kind: String?) -> String {
        switch kind {
        case "birthday": return "birthday.cake"
        case "anniversary": return "heart"
        case "holiday": return "tree"
        default: return "calendar"
        }
    }

    private func daysAway(_ occasion: GiftOccasion) -> Int {
        GiftListStore.daysAway(from: GiftListStore.nextOccurrence(month: occasion.month ?? 1, day: occasion.day ?? 1))
    }

    private func longDay(_ occasion: GiftOccasion) -> String {
        let date = GiftListStore.nextOccurrence(month: occasion.month ?? 1, day: occasion.day ?? 1)
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM d"
        return formatter.string(from: date)
    }

    private func beginEditOccasion(_ occasion: GiftOccasion) {
        editingOccasionID = occasion.id
        occLabel = occasion.label ?? ""
        occKind = occasion.kind ?? "custom"
        var components = DateComponents()
        components.year = Calendar.current.component(.year, from: Date())
        components.month = occasion.month ?? 1
        components.day = occasion.day ?? 1
        occDate = Calendar.current.date(from: components) ?? Date()
    }

    private func saveOccasion() async {
        guard let person else { return }
        let label = occLabel.trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty else {
            occError = "Add a name and a date for this occasion."
            return
        }
        occError = nil
        // The web: a label matching a holiday files as "holiday".
        let kind = GiftStateKit.holidays.contains { $0.label == label } ? "holiday" : occKind
        let parts = Calendar.current.dateComponents([.month, .day], from: occDate)
        let month = parts.month ?? 1
        let day = parts.day ?? 1
        let pid = person.id
        let editingID = editingOccasionID
        await giftStore.mutate(session: session) { state in
            var people = GiftStateKit.dicts(state["people"])
            for index in people.indices where GiftStateKit.str(people[index]["id"]) == pid {
                var occasions = GiftStateKit.dicts(people[index]["occasions"])
                if let editingID {
                    for oIndex in occasions.indices where GiftStateKit.str(occasions[oIndex]["id"]) == editingID {
                        occasions[oIndex]["label"] = label
                        occasions[oIndex]["kind"] = kind
                        occasions[oIndex]["month"] = month
                        occasions[oIndex]["day"] = day
                    }
                } else {
                    var occasion: GiftStateKit.Dict = [:]
                    occasion["id"] = "o-\(GiftStateKit.nowMillis())"
                    occasion["kind"] = kind
                    occasion["label"] = label
                    occasion["month"] = month
                    occasion["day"] = day
                    occasions.append(occasion)
                }
                people[index]["occasions"] = occasions
            }
            state["people"] = people
        }
        if giftStore.saveState != .failed {
            occLabel = ""
            editingOccasionID = nil
        }
    }

    private func deleteOccasion(_ occasion: GiftOccasion) async {
        guard let person else { return }
        let pid = person.id
        let oid = occasion.id
        await giftStore.mutate(session: session) { state in
            var people = GiftStateKit.dicts(state["people"])
            for index in people.indices where GiftStateKit.str(people[index]["id"]) == pid {
                var occasions = GiftStateKit.dicts(people[index]["occasions"])
                occasions.removeAll { GiftStateKit.str($0["id"]) == oid }
                people[index]["occasions"] = occasions
            }
            state["people"] = people
        }
    }

    // MARK: - Spending

    @ViewBuilder
    private func spendingSection(_ person: GiftPerson) -> some View {
        if giftStore.spent(for: person) > 0 || giftStore.yearlyBudget > 0 {
            Section(header: Text("Spending")) {
                LabeledContent {
                    Text(GiftListConstants.money(giftStore.spent(for: person)))
                } label: {
                    Label("Spent on \(firstName)", systemImage: "tag")
                }
                if giftStore.yearlyBudget > 0 {
                    LabeledContent {
                        Text(GiftListConstants.money(giftStore.spentTotal))
                    } label: {
                        Label("Spent on everyone", systemImage: "person.2")
                    }
                    LabeledContent {
                        Text(GiftListConstants.money(giftStore.yearlyBudget))
                    } label: {
                        Label("Yearly budget", systemImage: "target")
                    }
                }
            }
        }
    }

    // MARK: - Wish List & Needs (the web's pdWishes card)

    @ViewBuilder
    private func wishSection(_ person: GiftPerson) -> some View {
        Section(header: Text("🎁 Wish List & Needs")) {
            Text("What they want or need. When you buy one, tap Bought it and it moves down to their gifts.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                TextField("What do they want or need?", text: $wishText)
                Button("Add") {
                    Task { await addWish() }
                }
                .fontWeight(.semibold)
                .disabled(wishText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if wishes.isEmpty {
                Text("No wishes yet — type what they want or need above and tap Add.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(wishes) { gift in
                    wishCardView(gift)
                }
            }
        }
    }

    /// The web's wishRowHtml: photo, name, occasion, note — and
    /// ✔ Bought it (the web's data-mark="purchased"). Edit and
    /// Delete live ONLY inside the item (tap the card to open it;
    /// the form's Delete asks first) — Mary's rule, 2026-12-03,
    /// after a stray thumb hit Delete on the card face. No
    /// archive and no hiding line: a wish isn't bought or hidden
    /// yet.
    private func wishCardView(_ gift: GiftEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                giftThumb(gift)
                VStack(alignment: .leading, spacing: 5) {
                    Text(gift.name ?? "")
                        .font(.headline)
                    if let occasion = gift.occasionLabel, !occasion.isEmpty {
                        Label(occasion, systemImage: "calendar")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if let idea = gift.idea, !idea.isEmpty, idea != (gift.name ?? "") {
                        Text(idea).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: 14) {
                Button("✔ Bought it") {
                    Task { await setGiftStatus(gift, status: "purchased") }
                }
                .font(.subheadline).fontWeight(.semibold)
                Spacer()
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { editingGift = gift }
        .giftCard()
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// The web's wireQuickWish add: the typed wish lands as a
    /// "thinking" gift at the top of the list, in the web's own
    /// field shape (the same shape WishListView's save writes).
    private func addWish() async {
        guard let person else { return }
        let text = wishText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        let pid = person.id
        await giftStore.mutate(session: session) { state in
            var gift: GiftStateKit.Dict = [:]
            gift["id"] = "g-\(GiftStateKit.nowMillis())"
            gift["trackingStatus"] = ""
            gift["trackingUpdatedAt"] = ""
            gift["personId"] = pid
            gift["name"] = text
            gift["idea"] = ""
            gift["price"] = 0
            gift["boughtOn"] = ""
            gift["occasionLabel"] = "Any occasion"
            gift["hidingPlace"] = "Not hidden yet"
            gift["status"] = "thinking"
            gift["photo"] = NSNull()
            gift["shippingPhoto"] = NSNull()
            gift["carrier"] = ""
            gift["trackingNumber"] = ""
            var gifts = GiftStateKit.dicts(state["gifts"])
            gifts.insert(gift, at: 0)
            state["gifts"] = gifts
        }
        if giftStore.saveState != .failed {
            wishText = ""
        }
    }

    // MARK: - Gifts

    @ViewBuilder
    private func giftsSection(_ person: GiftPerson) -> some View {
        Section(header: Text("Gifts for \(firstName)")) {
            Button {
                showAddGift = true
            } label: {
                Label("Add a gift", systemImage: "plus")
                    .fontWeight(.semibold)
            }
            .buttonStyle(PrimaryButtonStyle())
            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 4, trailing: 20))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            Button {
                showWishList = true
            } label: {
                Label("Load \(firstName)'s wish list from a photo", systemImage: "camera")
            }
            .buttonStyle(SecondaryButtonStyle())
            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            Button {
                showOrderRead = true
            } label: {
                Label("Add gifts from an order email", systemImage: "envelope")
            }
            .buttonStyle(SecondaryButtonStyle())
            .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 8, trailing: 20))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            if gifts.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No gift ideas yet").fontWeight(.semibold)
                    Text("Add an idea now and fill in the details once you buy it.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else if boughtGifts.isEmpty {
                Text("Nothing bought yet — their wishes are in the list above.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(boughtGifts) { gift in
                    giftCardView(gift)
                }
            }
            archiveRow(person)
        }
    }

    private func giftCardView(_ gift: GiftEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                giftThumb(gift)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(gift.name ?? "")
                            .font(.headline)
                        Spacer()
                        if gift.displayPrice > 0 {
                            Text(GiftListConstants.money(gift.displayPrice))
                                .fontWeight(.semibold)
                        }
                        Menu {
                            Menu("Mark…") {
                                ForEach(GiftListConstants.statuses.filter { $0 != gift.normalizedStatus }, id: \.self) { value in
                                    Button("Mark \(GiftListConstants.statusLabels[value]?.lowercased() ?? value)") {
                                        Task { await setGiftStatus(gift, status: value) }
                                    }
                                }
                            }
                            Button("Edit gift") { editingGift = gift }
                            Button("Archive gift") { confirmArchiveGift = gift }
                            Button("Delete gift", role: .destructive) { confirmDeleteGift = gift }
                        } label: {
                            Image(systemName: "ellipsis")
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                                .contentShape(Rectangle())
                        }
                    }
                    HStack(spacing: 6) {
                        Text(gift.statusLabel)
                            .font(.caption).fontWeight(.semibold)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Theme.soft)
                            .clipShape(Capsule())
                        if let bought = gift.boughtOn, !bought.isEmpty {
                            Text("Bought \(bought)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if let occasion = gift.occasionLabel, !occasion.isEmpty {
                        Label(occasion, systemImage: "calendar")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if let hiding = gift.hidingPlace, !hiding.isEmpty {
                        Label("Hidden in: \(hiding)", systemImage: "eye.slash")
                            .font(.subheadline)
                            .foregroundStyle(Theme.orange)
                    } else {
                        Label("Not hidden yet", systemImage: "eye.slash")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if let idea = gift.idea, !idea.isEmpty, idea != (gift.name ?? "") {
                        Text(idea).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let tracking = gift.trackingNumber, !tracking.isEmpty {
                        Text("Tracking: \(tracking)\(gift.carrier.map { $0.isEmpty ? "" : " (\($0))" } ?? "")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let url = trackingURL(carrier: gift.carrier, number: tracking) {
                            Link(destination: url) {
                                Label("Track package\(gift.carrier.map { $0.isEmpty ? "" : " with \($0)" } ?? "")", systemImage: "truck.box")
                                    .font(.caption).fontWeight(.semibold)
                            }
                        }
                        if let status = gift.trackingStatus, !status.isEmpty {
                            Text(status)
                                .font(.caption2).fontWeight(.semibold)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Theme.soft)
                                .clipShape(Capsule())
                        }
                    }
                    if let ship = gift.shippingPhoto, !ship.isEmpty {
                        GiftPhotoView(dataURL: ship, size: 40)
                    }
                }
            }
        }
        .giftCard()
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    @ViewBuilder
    private func giftThumb(_ gift: GiftEntry) -> some View {
        if GiftPhoto.image(fromDataURL: gift.photo) != nil {
            GiftPhotoView(dataURL: gift.photo, size: 64)
        } else {
            RoundedRectangle(cornerRadius: 10)
                .fill(Theme.soft)
                .frame(width: 64, height: 64)
                .overlay(
                    Image(systemName: "gift")
                        .foregroundStyle(Theme.orange)
                )
        }
    }

    @ViewBuilder
    private func archiveRow(_ person: GiftPerson) -> some View {
        let archivedCount = (giftStore.list?.gifts ?? []).filter { $0.personId == person.id && $0.isArchived }.count
        NavigationLink {
            ArchivedView()
        } label: {
            HStack {
                Label("Archive", systemImage: "archivebox")
                Spacer()
                Text("\(archivedCount) gift\(archivedCount == 1 ? "" : "s") archived")
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Manage the person

    @ViewBuilder
    private func manageSection(_ person: GiftPerson) -> some View {
        Section(header: Text("About this person")) {
            Button("Edit \(firstName)'s details") { showEditPerson = true }
            Button(person.isArchived ? "Restore to my list" : "Archive this person") {
                Task { await setPersonArchived(person, archived: !person.isArchived) }
            }
            Text("Archiving hides \(person.displayName) from your lists and keeps their gifts. Deleting removes them for good.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Delete this person", role: .destructive) {
                confirmDeletePerson = true
            }
        }
    }

    // MARK: - Mutations

    private func setGiftStatus(_ gift: GiftEntry, status: String) async {
        let gid = gift.id
        await giftStore.mutate(session: session) { state in
            var gifts = GiftStateKit.dicts(state["gifts"])
            for index in gifts.indices where GiftStateKit.str(gifts[index]["id"]) == gid {
                gifts[index]["status"] = status
            }
            state["gifts"] = gifts
        }
    }

    private func setGiftArchived(_ gift: GiftEntry, archived: Bool) async {
        let gid = gift.id
        await giftStore.mutate(session: session) { state in
            var gifts = GiftStateKit.dicts(state["gifts"])
            for index in gifts.indices where GiftStateKit.str(gifts[index]["id"]) == gid {
                gifts[index]["archived"] = archived
            }
            state["gifts"] = gifts
        }
    }

    private func deleteGift(_ gift: GiftEntry) async {
        let gid = gift.id
        await giftStore.mutate(session: session) { state in
            var gifts = GiftStateKit.dicts(state["gifts"])
            gifts.removeAll { GiftStateKit.str($0["id"]) == gid }
            state["gifts"] = gifts
        }
    }

    private func setPersonArchived(_ person: GiftPerson, archived: Bool) async {
        let pid = person.id
        await giftStore.mutate(session: session) { state in
            var people = GiftStateKit.dicts(state["people"])
            for index in people.indices where GiftStateKit.str(people[index]["id"]) == pid {
                people[index]["archived"] = archived
            }
            state["people"] = people
        }
    }

    /// The web's pdDeleteBtn: the person AND their gifts go.
    private func deletePerson() async {
        guard let person else { return }
        let pid = person.id
        await giftStore.mutate(session: session) { state in
            var people = GiftStateKit.dicts(state["people"])
            people.removeAll { GiftStateKit.str($0["id"]) == pid }
            state["people"] = people
            var gifts = GiftStateKit.dicts(state["gifts"])
            gifts.removeAll { GiftStateKit.str($0["personId"]) == pid }
            state["gifts"] = gifts
        }
        if giftStore.saveState != .failed {
            dismiss()
        }
    }
}

/// The web app's trackingUrl, ported link-for-link: the
/// carrier's own tracking page, or YunTrack for the rest. The
/// page it opens is where the live shipping updates live —
/// tapping "Track package" on a gift is how a customer watches
/// a package move, the same on the web and in this app.
private func trackingURL(carrier: String?, number: String) -> URL? {
    let n = number.trimmingCharacters(in: .whitespacesAndNewlines)
    if n.isEmpty { return nil }
    let r = n.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? n
    switch carrier ?? "" {
    case "USPS": return URL(string: "https://tools.usps.com/go/TrackConfirmAction?tLabels=\(r)")
    case "UPS": return URL(string: "https://www.ups.com/track?tracknum=\(r)")
    case "FedEx": return URL(string: "https://www.fedex.com/fedextrack/?trknbr=\(r)")
    default: return URL(string: "https://www.yuntrack.com/parcelTracking?id=\(r)")
    }
}
