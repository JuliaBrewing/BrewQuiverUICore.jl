# View data: formatting, node and arrow summaries, details, tables, timeline, solutions.

@testset "View data" begin
    @testset "Formatting" begin
        @test format(1.0523u"sg") == "1.052 sg"
        @test format(23.14u"L") == "23.1 L"
        @test format(0.25u"L") == "250 mL"
        @test format(4.5u"kg") == "4.50 kg"
        @test format(0.3u"kg") == "300 g"
        @test format(0.0005u"kg") == "500 mg"
        @test format(0.0u"kg") == "0 g"
        @test format(5.23u"percent") == "5.2%"
        @test format(34.6u"IBU") == "35 IBU"
        @test format(8.43u"SRM") == "8.4 SRM"
        @test format(67u"°C") == "67.0 °C"
        @test format(60.0u"minute") == "60 min"
        @test format(14.0u"d") == "14.0 d"
        @test format(2.4u"volsCO2") == "2.40 vols"
        @test format(150.0u"mg/L") == "150 mg/L"
        @test format(1.0u"L/kg") == "1.00 L/kg"
        @test format(4.0u"L/hr") == "4.0 L/h"
        @test format(0.1u"hr^-1") == "0.10 1/h"
        @test format(2.0u"m/s^2") == "2 m/s^2"
        @test format(2.0u"m") == "2 m"                    # three significant digits
        @test format(3.14159u"m") == "3.14 m"
        @test format(1.0523u"sg"; digits = 4) == "1.0523 sg"
        @test format(1.0u"kg"; unit = u"g") == "1000 g"
        @test format(5.4321) == "5.43"
        @test format(2) == "2"
        @test format(missing) == "–" && format(nothing) == "–"
        @test format(:kettle) == ":kettle"
        @test format(Remaining(10u"minute")) == "10 min remaining"
        @test format(At(70u"minute")) == "at 70 min"
        # ingredients and priming sugars, by name (#19)
        @test format(pale) == "Pale ale malt" && format(STARTER_LIBRARY["Citra"]) == "Citra"
        @test format(CornSugar()) == "Corn sugar" == STARTER_LIBRARY["Corn sugar"].name
        @test format(Sucrose()) == "Table sugar" == STARTER_LIBRARY["Table sugar"].name
        @test format(Glucose()) == "Glucose" && format(PrimingSugar(0.3)) == "Priming sugar (30% CO₂)"
        @test [format(f.value) for f in fields(Prime(sugar = CornSugar()))][1] == "Corn sugar"
        @test format(UnitPreferences(), CornSugar()) == "Corn sugar"
        @test display_digits(u"sg") == 3 && display_digits(u"m") === nothing
    end

    s = batch_session()
    select!(s, NodeRef(:wort), ArrowRef(:cascade, :kettle, 2))
    res = result(s)

    @testset "Node summaries" begin
        w = node_summary(s, :wort)
        @test w.label == :wort && w.vessel == :kettle && w.kind == :stage
        @test w.contents == ""
        @test w.volume ≈ uconvert(u"L", volume(res[:wort]))
        @test w.gravity ≈ gravity(res[:wort])
        @test w.ibu ≈ ibu(res[:wort])
        @test w.abv ≈ 0u"percent" atol = 1e-9u"percent"
        @test w.srm isa Unitful.Quantity && w.temperature ≈ 100u"°C"
        @test w.mash_ph === missing                        # no grain left to mash
        @test w.color == srm_hex(w.srm)
        @test w.selected && !w.changed && isempty(w.warnings)

        b = node_summary(s, :bottles)
        @test b.kind == :product && b.abv > 4u"percent" && b.carbonation > 2u"volsCO2"
        p = node_summary(s, :pale)
        @test p.kind == :lot && p.contents == "4.50 kg Pale ale malt"
        @test p.volume === missing && p.gravity === missing
        @test p.color == srm_hex(3u"°L")                   # the color of the malt
        m = node_summary(s, :mash)
        @test 5 < m.mash_ph < 6
        @test node_summary(s, :strike_water).color === nothing
        @test node_summary(s, :kettle).color == "#ffcc00"  # the user's color
        @test [x.label for x in node_summaries(s)] == nodes(quiver(s))
        @test_throws ArgumentError node_summary(s, :nowhere)

        # changed nodes, and warnings
        apply!(s, SetAmount(:crystal, 0.4u"kg"))
        @test node_summary(s, :wort).changed && !node_summary(s, :cascade).changed
        undo!(s)
        q = single_batch()
        equip!(q, :kettle, Vessel(capacity = 20u"L"))
        add!(q, :roast, Fermentable("Roasted barley"; color = 500u"°L") => 0.2u"kg")
        connect!(q, :roast => :mash)
        s2 = Session(q)
        @test any(occursin("capacity", w) for w in node_summary(s2, :kettle).warnings)
        @test any(occursin("distilled water pH", w) for w in node_summary(s2, :mash).warnings)
        # the pH warnings are among those of the session, once, as those of the node (#18)
        ph = [w for w in warnings(s2) if occursin("distilled water pH", w.message)]
        @test length(ph) == 1 && only(ph).node === :mash
        @test node_summary(s2, :mash).warnings == [w.message for w in warnings(s2, :mash)]
        @test sum(length(x.warnings) for x in node_summaries(s2)) == length(warnings(s2))
        apply!(s2, RemoveArrow(:roast, :mash, 1)); apply!(s2, RemoveNode(:roast))
        @test !any(w -> occursin("Roasted", w.message), warnings(s2))      # (gone with the brew)

        # concrete fields, each quantity in a fixed unit (#21)
        @test all(T -> T === Missing || isconcretetype(T), [u for T in fieldtypes(NodeSummary) for u in Base.uniontypes(T)])
        @test w.volume isa typeof(1.0u"L") && w.gravity isa typeof(1.0u"sg") && w.abv isa typeof(1.0u"percent")
        @test w.temperature isa typeof(1.0u"°C") && w.srm isa typeof(1.0u"SRM") && w.ibu isa typeof(1.0u"IBU")
        @test isconcretetype(ArrowSummary) && isconcretetype(ArrowParameter)
        # a quiver that does not brew has no results
        f = node_summary(Session(overdrawn()), :a)
        @test f.volume === missing && f.mash_ph === missing && f.color === nothing
    end

    @testset "Groups and tables" begin
        g = vessel_groups(s)
        @test first(g) == (nothing => [:pale, :crystal, :cascade, :yeast, :strike_water,
                                       :sparge_water, :priming_sugar])
        @test [v for (v, _) in g] == [nothing, :mashtun, :kettle, :fermentor, :bottles]
        @test g[3] == (:kettle => [:kettle, :wort, :chilled])
        t = results_table(s)
        @test t.header == ["Node", "Vessel", "Volume", "Gravity", "OG", "ABV", "IBU", "Color", "Temp.", "Mash pH"]
        @test length(t.rows) == length(nodes(quiver(s)))
        @test t.rows isa Vector{Vector{String}}                       # concrete rows (#21)
        row = t.rows[findfirst(r -> r[1] == "wort", t.rows)]
        @test row[2] == "kettle" && row[4] == format(gravity(res[:wort]))
        @test t.rows[1][2] == "–" && t.rows[1][end] == "–"            # a lot: no vessel, no pH
        us = Session(single_batch(); units = UnitPreferences(; volume = u"gal"))
        @test endswith(results_table(us).rows[findfirst(r -> r[1] == "wort", t.rows)][3], "gal")
        t2 = results_table(s; columns = [:ibu => "IBU"])
        @test t2.header == ["Node", "Vessel", "IBU"] && all(length(r) == 3 for r in t2.rows)
    end

    @testset "Arrows" begin
        a = arrow_summary(s, :cascade, :kettle, 2)
        @test a.kind == "Transfer" && a.selected
        p = Dict(x.name => x for x in a.parameters)                  # the fields given (#21)
        @test p[:amount].text == "25 g" && p[:amount].value ≈ 0.025 && p[:amount].unit == "kg"
        @test p[:timing].text == "10 min remaining" && isnan(p[:timing].value) && p[:timing].unit == ""
        @test !any(x -> x.name === :retain, arrow_summary(s, :rested, :kettle).parameters)   # (not given)
        @test only(x for x in arrow_summary(s, :bottling, :bottles).parameters if x.name === :sugar).text == "Corn sugar"
        f = only(x for x in arrow_summary(Session(partigyle()), :hops, :kettle1).parameters if x.name === :amount)
        @test f.text == "50 g"
        @test isconcretetype(typeof(a)) && isconcretetype(typeof(first(fields(Boil()))))
        @test a.duration isa typeof(1.0u"minute") && a.moved_mass isa typeof(1.0u"kg")
        @test a.moved_mass ≈ 25u"g" && a.moved_volume ≈ 0u"L"
        b = arrow_summary(s, ArrowRef(:kettle, :wort))
        @test b.kind == "Boil" && b.duration ≈ 60u"minute"
        @test b.released_water ≈ 4u"kg" rtol = 0.01
        @test !b.selected
        @test length(arrow_summaries(s)) == length(arrows(quiver(s)))
        @test_throws ArgumentError arrow_summary(s, :kettle, :wort, 2)
        @test arrow_summary(Session(overdrawn()), :w, :a).moved_volume === missing

        fs = fields(Boil())
        @test [f.name for f in fs] == [:time, :evaporation, :stand, :stand_temperature]
        e = fs[2]
        @test e.label == "evaporation" && e.optional && !e.fraction
        @test Set(e.units) == Set([u"L/hr", u"hr^-1"])
        t = only(f for f in fields(Transfer(0.5)) if f.name == :amount)
        @test t.fraction && t.optional && t.value == 0.5 && Set(t.units) == Set([u"L", u"kg"])
        @test only(f for f in fields(MashRest()) if f.name == :conversion).fraction
        v = fields(Vessel(capacity = 30u"L"))
        @test v[1].name == :name && isempty(v[1].units)
        @test v[2].value ≈ 30u"L" && v[2].units == [u"L"]
    end

    @testset "Details" begin
        d = node_detail(s, :kettle)
        @test d isa NodeDetail && d.summary.label == :kettle
        @test d.initial.text == "nothing" && isempty(d.initial.solids)
        @test d.contents isa ContentsDetail && d.contents.text == "new contents"
        @test length(d.contents.solids) == length(res[:kettle].solids)
        @test d.amount == "" && d.ingredient == ""
        @test [(a.source, a.index) for a in d.incoming if a.source == :cascade] == [(:cascade, 1), (:cascade, 2)]
        @test only(d.outgoing).kind == "Boil"
        @test d.incoming isa Vector{ArrowSummary} && node_detail(s, :pale).incoming isa Vector{ArrowSummary}
        @test arrow_summaries(s) isa Vector{ArrowSummary}
        rows = solid_rows(res[:kettle])
        hops = [r for r in rows if r.name == "Cascade"]
        @test Set(r.timing for r in hops) == Set([Remaining(60u"minute"), Remaining(10u"minute")])
        @test any(r -> r.kind == "Residue", solid_rows(res[:grain_bed]))
        @test any(r -> r.kind == "HopMatter", solid_rows(res[:wort]))
        @test any(r -> r.kind == "YeastCake", solid_rows(res[:beer]))
        l = liquor_rows(res[:beer])
        @test [r.name for r in l] == ["water", "extract", "alcohol", "iso-alpha acids", "CO₂", "temperature"]
        @test l[3].value > 0u"kg"
        @test [r.ion for r in mineral_rows(res[:wort])][1] == "calcium"
        @test isempty(mineral_rows(res[:pale]))
        g = node_detail(s, :grain_bed)
        @test g.leftover == contents_detail(s, leftover(res, :grain_bed))
        @test any(r -> r.kind == "Residue" && r.unit == "kg", g.leftover.solids)
        @test node_detail(Session(overdrawn()), :w).contents === nothing
        @test node_detail(Session(overdrawn()), :w).leftover === nothing
        # the rows of contents, in the units of the session
        c = contents_detail(s, res[:kettle])
        hops = [r for r in c.solids if r.name == "Cascade"]
        @test all(r -> r.kind == "Addition" && r.unit == "kg", hops)
        @test Set(r.timing for r in hops) == Set(["60 min remaining", "10 min remaining"])
        @test [r.name for r in c.liquid] == ["water", "extract", "alcohol", "iso-alpha acids", "CO₂", "temperature"]
        @test all(r -> r.kind == "liquid", c.liquid) && c.liquid[end].unit == "°C"
        @test [r.name for r in c.minerals][1] == "calcium" && all(r -> r.unit == "mg/L", c.minerals)
        @test isempty(contents_detail(s, res[:pale]).minerals)
        @test c == contents_detail(s, res[:kettle])
        # a lot: its amount and ingredient
        p = node_detail(s, :pale)
        @test p.ingredient == "Pale ale malt" && p.amount == contents_text(s, quiver(s)[:pale].initial)
        @test only(p.initial.solids).text == format(s, 4.5u"kg"; role = :fermentable)
        w = node_detail(s, :strike_water)
        @test w.ingredient == "" && endswith(w.amount, "L")
    end

    @testset "Arrow fields and edits" begin
        t = Session(template("single batch"))
        fs = arrow_fields(t, :kettle, :wort)
        @test fs isa Vector{ArrowField}
        @test [f.name for f in fs] == [:time, :evaporation, :stand, :stand_temperature]
        @test fs[1].text == "60 min" && fs[1].value == 60 && fs[1].unit == "min" && fs[1].given && fs[1].editable
        @test fs[2].optional && !fs[1].optional
        @test arrow_fields(t, ArrowRef(:kettle, :wort, 1)) == fs
        @test [p.name for p in arrow_summary(t, :kettle, :wort).parameters] == [f.name for f in fs if f.given]
        conv = only(f for f in arrow_fields(t, :mash, :rested) if f.name == :conversion)
        @test conv.text == "95.0%" && conv.value == 0.95 && conv.unit == ""
        hop = arrow_fields(t, :cascade, :kettle)
        @test hop[2].name == :timing && hop[2].text == "60 min remaining" && isnan(hop[2].value)
        sugar = arrow_fields(t, :bottling, :bottles)[1]
        @test sugar.text == "Corn sugar" && !sugar.editable
        @test_throws ArgumentError arrow_fields(t, :kettle, :mash)
        # edits of what a user types
        edit_arrow_field!(t, :kettle, :wort, 1, :time, "75")
        @test quiver(t)[:kettle => :wort, 1].time == 75u"minute" && arrow_fields(t, :kettle, :wort)[1].text == "75 min"
        edit_arrow_field!(t, :kettle, :wort, 1, :evaporation, "")
        @test quiver(t)[:kettle => :wort, 1].evaporation === nothing && !arrow_fields(t, :kettle, :wort)[2].given
        edit_arrow_field!(t, ArrowRef(:mash, :rested, 1), :conversion, "90%")
        @test quiver(t)[:mash => :rested, 1].conversion ≈ 0.9
        edit_arrow_field!(t, :mash, :rested, 1, :conversion, "0.85")
        @test quiver(t)[:mash => :rested, 1].conversion ≈ 0.85
        edit_arrow_field!(t, :cascade, :kettle, 1, :timing, "10 min remaining")
        @test quiver(t)[:cascade => :kettle, 1].timing == Remaining(10u"minute")
        edit_arrow_field!(t, :cascade, :kettle, 1, :timing, "at 30 min")
        @test quiver(t)[:cascade => :kettle, 1].timing == At(30u"minute")
        edit_arrow_field!(t, :cascade, :kettle, 1, :amount, "10 g")
        @test quiver(t)[:cascade => :kettle, 1].amount ≈ 0.01u"kg"
        edit_arrow_field!(t, :cascade, :kettle, 1, :amount, "15")        # (in g, as shown)
        @test quiver(t)[:cascade => :kettle, 1].amount ≈ 0.015u"kg"
        edit_arrow_field!(t, :cascade, :kettle, 1, :amount, "50%")
        @test quiver(t)[:cascade => :kettle, 1].amount ≈ 0.5
        edit_arrow_field!(t, :wort, :chilled, 1, :temperature, "68 F")
        @test quiver(t)[:wort => :chilled, 1].temperature ≈ 20u"°C"
        @test canundo(t) && undo_description(t) == "Set the temperature of :wort => :chilled to 20 °C"
        @test_throws CommandError edit_arrow_field!(t, :mash, :rested, 1, :conversion, "150%")
        @test_throws ArgumentError edit_arrow_field!(t, :mash, :rested, 1, :time, "")
        @test_throws ArgumentError edit_arrow_field!(t, :mash, :rested, 1, :time, "5 kg")
        @test_throws ArgumentError edit_arrow_field!(t, :bottling, :bottles, 1, :sugar, "glucose")
        @test_throws ArgumentError edit_arrow_field!(t, :mash, :rested, 1, :nope, "1")
        @test_throws ArgumentError edit_arrow_field!(t, :cascade, :kettle, 1, :timing, "soon")
        @test_throws ArgumentError edit_arrow_field!(t, :cascade, :kettle, 1, :amount, "3 min")
        # the amount of a lot
        edit_amount!(t, :pale, "5 kg")
        @test only(quiver(t)[:pale].initial.solids).amount ≈ 5u"kg"
        edit_amount!(t, :yeast, "2")
        @test only(quiver(t)[:yeast].initial.solids).amount == 2 && node_detail(t, :yeast).amount == "2 × US-05"
        edit_amount!(t, :strike_water, "17")
        @test volume(quiver(t)[:strike_water].initial) ≈ 17u"L"
        @test_throws ArgumentError edit_amount!(t, :mash, "2 kg")
        @test_throws ArgumentError edit_amount!(t, :pale, "")
        @test_throws ArgumentError edit_amount!(t, :yeast, "2 kg")
    end

    @testset "Timeline" begin
        rows = timeline_rows(s; start = 8u"hr")
        @test [r.label for r in rows] == nodes(quiver(s))
        k = only(r for r in rows if r.label == :kettle)
        @test k.vessel == :kettle && k.ready ≥ k.arrive ≥ 8u"hr"
        @test only(r for r in rows if r.label == :bottles).leave === nothing
        b = vessel_bookings(s)
        @test [v for (v, _) in b.vessels] == [:mashtun, :kettle, :fermentor, :bottles]
        @test b.makespan > 14u"d"
        @test isempty(b.overlaps)
        last_booking = last(last(b.vessels).second)
        @test last_booking.label == :bottles && last_booking.to ≈ b.makespan
        @test isempty(timeline_rows(Session(overdrawn())))
        @test vessel_bookings(Session(overdrawn())) === nothing
    end

    @testset "Solutions" begin
        s3 = batch_session()
        sol = apply!(s3, Solve([:fermentor => gravity => 1.050u"sg", :wort => ibu => 30u"IBU"],
                               [Amount(:pale, :crystal), Amount(:cascade)]))
        r = solution_rows(sol)
        @test r.converged && r.iterations ≥ 1
        @test [p.name for p in r.parameters] == ["amount of :pale, :crystal", "amount of :cascade"]
        @test UI._parameter_name(Setting(:cascade => :kettle, :amount; index = 2)) ==
              "amount of :cascade => :kettle #2"
        @test r.targets[1].node == :fermentor && r.targets[1].quantity == "gravity"
        @test r.targets[1].reached ≈ 1.050u"sg" && r.targets[2].goal == 30u"IBU"
        # as concrete data with texts
        c = solution_rows(s3, sol)
        @test c isa SolutionRows && c.converged == r.converged && c.iterations == r.iterations
        @test [p.name for p in c.parameters] == [p.name for p in r.parameters]
        @test startswith(c.parameters[1].text, "× ")
        @test c.targets[1] == SolvedTarget(:fermentor, "gravity", "1.050 sg", "1.050 sg")
        @test c.targets[2].quantity == "ibu" && c.targets[2].goal == format(30u"IBU")
        sol = apply!(s3, Solve(Target[Target(:fermentor, "gravity", 12.0, "plato")],
                               Setting(:rested => :kettle, :absorption)))
        c = solution_rows(s3, sol)
        @test c.parameters[1].name == "absorption of :rested => :kettle"
        @test c.parameters[1].text == only(f.text for f in arrow_fields(s3, :rested, :kettle) if f.name === :absorption)
        @test c.targets[1].goal == "12.0 °P"
    end
end

@testset "SetEquipmentField" begin
    s = batch_session()
    doc = state(s)
    apply!(s, SetEquipmentField(:kettle, :dead_space, 1.5u"L"))
    @test equipment(quiver(s), :kettle).dead_space ≈ 1.5u"L"
    @test equipment(quiver(s), :kettle).evaporation ≈ 4u"L/hr"      # the rest is kept
    apply!(s, SetEquipmentField(:fermentor, :capacity, 25u"L"))     # a new equipment
    @test equipment(quiver(s), :fermentor).capacity ≈ 25u"L"
    @test describe(SetEquipmentField(:kettle, :dead_space, 1.5u"L")) == "Set the dead space of the kettle to 1.5 L"
    @test_throws CommandError apply!(s, SetEquipmentField(:kettle, :colour, 1))
    @test_throws CommandError apply!(s, SetEquipmentField(:kettle, :capacity, -1u"L"))
    undo!(s); undo!(s)
    @test state(s) == doc && uptodate(s)
end
