# The precompile workload: what every frontend does first (open a quiver, brew it, edit,
# undo and redo, arrange it, and read its view data), compiled with the package, so that
# the first of each is not slow.

using PrecompileTools: @setup_workload, @compile_workload

@setup_workload begin
    @compile_workload begin
        mktempdir() do dir
            path = joinpath(dir, "batch.quiver.json")
            save!(Session(template("single batch")), path)
            s = open_session(path)
            q = quiver(s)
            # edits, a transaction, undo and redo
            apply!(s, SetAmount(:pale, 4.8u"kg"))
            apply!(s, SetTemperature(:strike_water, 74.0u"°C"))
            apply!(s, SetArrowField(:kettle, :wort, 1, :time, 70.0u"minute"))
            apply!(s, SetIngredient(:crystal, STARTER_LIBRARY["Crystal 40"]))
            hop = STARTER_LIBRARY["Citra"]
            label = fresh_label(s, hop.name)
            apply!(s, AddNode(label, hop => default_amount(s, hop)))
            apply!(s, Connect(label => :kettle, Transfer(10.0u"g"; remaining = 5.0u"minute")))
            transaction(s, "Move") do
                apply!(s, MoveNode(:mash, [0.0, 1.0]))
                apply!(s, MoveNode(:rested, [1.0, 1.0]))
            end
            apply!(s, SetView(:kettle, "color", "#ffcc00"))
            apply!(s, RemoveNode(label))
            undo!(s); undo!(s); redo!(s)
            layout!(s)
            select!(s, NodeRef(:wort))
            # the view data
            node_summaries(s); arrow_summaries(s); results_table(s); history(s)
            d = node_detail(s, :kettle)
            c = result(s)[:kettle]
            solid_rows(c); liquor_rows(c); mineral_rows(c)
            arrow_fields(s, :kettle, :wort)
            edit_arrow_field!(s, :kettle, :wort, 1, :time, "60 min")
            edit_amount!(s, :pale, "4.5 kg")
            fields(q[:kettle => :wort, 1]); fields(q[:bottling => :bottles, 1])
            timeline_rows(s); vessel_bookings(s); positions(s)
            format(s, 4.5u"kg"; role = :fermentable); format(1.050u"sg")
            parse_value(s, "25", 27.0u"L")
            search_ingredients(s, "pale")
            search_styles("ipa"); style_check(s, :bottles, find_style("18B"))
            save!(s)
        end
    end
end
