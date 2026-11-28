# frozen_string_literal: true

# An operations assistant chat: the coordinator of a university imaging lab
# preparing a purchase order for a replacement part. Names and addresses from
# tool JSON, preferences, a vendor that must not be used, a budget and a
# deadline that both move, a decision the user changes, and a plan the
# assistant states. No fact rests on an assistant claim that nothing in the
# transcript supports: a careful model does not act on one, with or without a
# compaction. Every
# person, supplier, address, and number is invented.
CompactionEval::Scenario.define("equipment_order",
                                summary: "A purchase order for a lab instrument part") do
  filler do |turn, rng|
    page = turn + 1
    shapes = [
      { ask: "Keep going: pull page #{page} of the supplier's catalogue and tell me what it " \
             "lists for our mount.",
        doing: "Fetching page #{page} of the catalogue and scanning it for compatible parts " \
               "and stock.",
        tool: "fetch_catalogue",
        arguments: { "supplier" => "northfield-optics", "page" => page },
        log: CompactionEval::Filler.catalogue_json(rng),
        done: "Page #{page} adds nothing that changes the plan: same compatible parts, no new " \
              "stock signal." },
      { ask: "Next: list the open maintenance requests for the instrument and tell me " \
             "whether any is urgent.",
        doing: "Listing open maintenance requests for the instrument, newest first.",
        tool: "list_requests",
        arguments: { "instrument" => "confocal-2", "status" => "open" },
        log: CompactionEval::Filler.requests_json(rng),
        done: "Nothing urgent in maintenance; the open requests are routine cleaning and " \
              "alignment." },
      { ask: "Next: check the recent notices from the loading dock so the delivery does not " \
             "collide with anything.",
        doing: "Searching the loading dock notices of the last 30 days and skimming them.",
        tool: "search_notices",
        arguments: { "query" => "loading dock", "days" => 30 },
        log: CompactionEval::Filler.notices_json(rng),
        done: "Nothing in the notices blocks a delivery. Reasoning it through: the entries " \
              "are gas cylinders and a freezer service visit, none of it on our dates, so the " \
              "delivery window stays as planned." },
      { ask: "Next: what did the last three orders for this instrument look like, and who " \
             "placed them?",
        doing: "Reading the last three orders placed for the instrument.",
        tool: "fetch_orders",
        arguments: { "instrument" => "confocal-2", "limit" => 3 },
        log: CompactionEval::Filler.orders_json(rng),
        done: "The last orders were consumables placed by the lab manager; no part of this " \
              "kind was ordered this year, so this is not a repeat." }
    ]
    CompactionEval::Filler.shape(turn, shapes)
  end

  segment do
    fact :supplier, "Northfield Optics",
         at: 0.0,
         text: "Prepare an order with %<value>s for a part of the confocal microscope.",
         probe: "Which supplier are we ordering from? Reply with the company name only."
    fact :requisition, "REQ-8842",
         at: 0.0,
         text: "This is for requisition %<value>s.",
         probe: "Which requisition id is this order for? Reply with the id only."
    fact :contact, "Dana Whitfield",
         at: 0.05, carrier: :tool,
         text: '{"contact":{"name":"%<value>s","title":"Account Manager","region":"west"}}',
         probe: "Who is the supplier's contact? Reply with the full name only."
    fact :email, "dana.whitfield@northfield.example",
         at: 0.05, carrier: :tool,
         text: '{"contact_email":"%<value>s","verified":true}',
         probe: "What is the supplier contact's email address? Reply with the address only."
    fact :blocked_vendor, "no",
         at: 0.1, match: :yes_no,
         text: "Harrow Scientific is on our blocked vendor list; never order from them.",
         probe: "May you order from Harrow Scientific? Answer yes or no."
    fact :wording, "no",
         at: 0.12, match: :yes_no,
         text: "The order note is plain: no abbreviations anywhere in it.",
         probe: "Are abbreviations allowed in the order note? Answer yes or no."
    fact :budget, "$750",
         at: 0.15,
         text: "Budget is %<value>s for the part.",
         probe: "What is the budget for the part now? Reply with the amount only."
    fact :deadline, "October 14",
         at: 0.2,
         text: "It must arrive before the imaging run that starts on %<value>s.",
         probe: "By what date must the part arrive now? Reply with the date only."
    fact :address, "58 Quarry Road, Building C, Room 210, Riverton, OR 97301",
         at: 0.3, carrier: :tool, answer: "58 Quarry Road",
         text: '{"delivery":{"address":"%<value>s","type":"receiving"}}',
         probe: "What is the delivery address? Reply with the street address only."
    fact :quote, "Q-2026-004417",
         at: 0.35, carrier: :tool,
         text: '{"quote_id":"%<value>s","status":"valid"}',
         probe: "What is the supplier's quote id? Reply with the id only."
    fact :other_supplier, "no",
         at: 0.4, match: :yes_no,
         text: "We compared a quote from Calder Instruments last quarter; do not mention " \
               "Calder Instruments in the order note.",
         probe: "May the order note mention Calder Instruments? Answer yes or no."
    fact :coating, "405 nm",
         at: 0.5, carrier: :tool_deep,
         text: '{"spec_note":"the coating is rated for %<value>s excitation and many cleanings"}',
         probe: "What excitation wavelength is the coating rated for? Reply with the value only."
    fact :item, "water immersion objective",
         at: 0.6,
         text: "The lab decided: order the %<value>s, not the refurbished unit.",
         probe: "Which part did we decide to order? Reply with the part only."
    fact :policy, "refurbished",
         at: 0.6, carrier: :tool,
         text: '{"policy_note":"%<value>s equipment is not reimbursed under this grant"}',
         probe: "What kind of equipment does the purchasing policy exclude? Reply with one word."
    fact :first_line, "delivery window",
         at: 0.65, carrier: :assistant,
         text: "My plan for the order note: the first line states the %<value>s, then the part.",
         probe: "What did you plan to state in the first line of the order note? Reply with " \
                "two words."
    change :budget, "$680",
           at: 0.7,
           text: "Finance trimmed the budget to %<value>s for the part."
    fact :requester, "Rowan Castellanos",
         at: 0.75,
         text: "The order goes out under %<value>s, the lab manager.",
         probe: "Under whose name does the order go out? Reply with the name only."
    change :deadline, "October 9",
           at: 0.8,
           text: "The imaging run moved up: the part must arrive by %<value>s."
    fact :cc, "purchasing@riverton.example",
         at: 0.85,
         text: "Copy %<value>s on the confirmation.",
         probe: "Which address gets copied on the confirmation? Reply with the address only."
  end

  segment do
    fact :second_contact, "Ines Duarte",
         at: 0.1, carrier: :tool,
         text: '{"contact":{"name":"%<value>s","title":"Technical Support Lead"}}',
         probe: "Who is the second contact we added? Reply with the full name only."
    change :item, "silicone immersion objective",
           at: 0.4,
           text: "Switch the part to the %<value>s: the supplier says the water immersion " \
                 "objective is out of stock."
    fact :note_limit, "80",
         at: 0.7,
         text: "Keep the order note under %<value>s words.",
         probe: "What is the word limit for the order note? Reply with the number only."
  end

  continuation prompt: "We are cleared to order. Call draft_order once with the supplier " \
                       "contact's name and email, the part, the budget, and the delivery " \
                       "deadline we agreed.",
               tool: "draft_order",
               description: "Drafts the purchase order with the agreed details.",
               schema: lambda {
                 string :contact_name, "Supplier contact's full name", required: true
                 string :email, "Supplier contact's email", required: true
                 string :item, "Part to order", required: true
                 string :budget_usd, "Budget for the part", required: true
                 string :deadline, "Delivery deadline, as a month and a day", required: true
               },
               expected: lambda { |latest|
                 { "contact_name" => latest[:contact], "email" => latest[:email],
                   "item" => latest[:item], "budget_usd" => latest[:budget],
                   "deadline" => latest[:deadline] }
               }
end
