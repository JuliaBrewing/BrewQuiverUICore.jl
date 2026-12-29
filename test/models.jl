# Models, inventory and export.

using BeerJSON: BeerJSONParser

# the brew of a session is that of its quiver with its models
uptodate_with(s) = isbrewed(s) && same_brew(result(s), brew(quiver(s); models = models(s)))

@testset "Models" begin
    @test [first(v) for v in values(MODEL_CHOICES)] ==
          [DEFAULT_MODELS[k] for k in keys(MODEL_CHOICES)]
    s = batch_session()
    select!(s, NodeRef(:wort))
    res, doc = result(s), state(s)
    @test models_in_use(s).bitterness == Tinseth()
    cmd = set_model(s, :bitterness, Rager())
    @test cmd == SetModels((bitterness = Rager(),))
    @test describe(cmd) == "Use the models bitterness Rager"
    @test describe(SetModels((;))) == "Use the default models"
    apply!(s, cmd)
    @test models(s) == Models(bitterness = Rager()) && models_in_use(s).bitterness == Rager()
    @test result(s).models.bitterness == Rager() && uptodate_with(s)
    @test !(ibu(result(s)[:wort]) ≈ ibu(res[:wort])) && :wort in changed(s)
    @test state(s) == doc                                   # the quiver is the same
    apply!(s, set_model(s, :color, Daniels()))
    @test models(s) == Models(bitterness = Rager(), color = Daniels())
    @test describe(SetModels(models(s))) == "Use the models bitterness Rager, color Daniels"
    undo!(s); undo!(s)
    @test models(s) == Models() && same_brew(result(s), res) && selection(s) == [NodeRef(:wort)]
    redo!(s)
    @test models(s) == Models(bitterness = Rager())
    @test_throws ArgumentError SetModels((bitterness = Morey(),))   # not a command at all
    @test_throws ArgumentError SetModels((sweetness = Rager(),))
    @test_throws ArgumentError set_model(s, :bitterness, Morey())
    @test_throws ArgumentError revert_record(cmd, quiver(s))
    @test models(s) == Models(bitterness = Rager())
end

@testset "The models window" begin
    s = batch_session()
    cs = model_choices(s)
    @test [c.kind for c in cs] == collect(keys(MODEL_CHOICES))
    @test cs[1] == ModelChoice(:bitterness, "bitterness", ["Tinseth", "Rager"], 1)
    @test all(c.chosen == 1 for c in cs)                    # the defaults, in use
    @test [length(c.choices) for c in cs] == [length(v) for v in values(MODEL_CHOICES)]

    # the choice by its index, as a window has it
    @test set_model(s, :bitterness, 2) == SetModels((bitterness = Rager(),))
    apply!(s, set_model(s, :color, 3))
    @test models_in_use(s).color == Mosher()
    @test model_choices(s)[2] == ModelChoice(:color, "color",
        ["Morey", "Daniels", "Mosher", "DrueyDaniels", "DrueyNoonan"], 3)
    undo!(s)
    @test model_choices(s)[2].chosen == 1
    @test_throws ArgumentError set_model(s, :sweetness, 1)
    @test_throws ArgumentError set_model(s, :color, 9)
    @test_throws ArgumentError set_model(s, :color, 0)
end


@testset "Inventory and export" begin
    s = batch_session()
    lib = Library()
    push!(lib, pale; stock = 3u"kg")
    push!(lib, cascade; stock = 100u"g")
    push!(lib, us05; stock = 2)
    set_library!(s, lib)
    rows = inventory_rows(s)
    @test [r.name for r in rows] == sort([r.name for r in rows])
    p = only(r for r in rows if r.name == "Pale ale malt")
    @test p.needed ≈ 4.5u"kg" && p.stock ≈ 3u"kg" && p.short
    c = only(r for r in rows if r.name == "Cascade")
    @test c.needed ≈ 50u"g" && !c.short
    x = only(r for r in rows if r.name == "Crystal 60")
    @test x.stock === nothing && x.short                      # not in the library
    messages = consume_stock!(s)
    @test any(occursin("Pale ale malt", m) for m in messages)
    @test iszero(stock(lib, "Pale ale malt")) && stock(lib, "Cascade") ≈ 50u"g"
    mktempdir() do dir
        f = save_library(s, joinpath(dir, "lib.json"))
        @test stock(Library(f), "Cascade") ≈ 50u"g"
        @test stock(Library(f), "US-05") == 1                    # a count of packs, kept
        r = export_recipes(s, joinpath(dir, "recipes.json"))
        doc = readjson(BeerJSONParser, r).beerjson
        @test length(doc.recipes) == length(products(result(s), quiver(s)))
    end
    f = Session(overdrawn())
    @test isempty(inventory_rows(f))
    @test_throws ArgumentError consume_stock!(f)
    @test_throws ArgumentError export_recipes(f, "x.json")
end

@testset "Refractometer" begin
    s = batch_session()
    doc, h = state(s), length(s.history.undo)
    @test model_choices(s)[end] == ModelChoice(:refractometer, "refractometer",
                                               ["TerrillCubic", "TerrillLinear"], 1)
    r = refractometer(s, "12", "6.5")
    @test r.initial == 12.0u"Brix" && r.final == 6.5u"Brix"
    @test r.original_gravity ≈ refractometer_gravity(12u"Brix")
    @test r.final_gravity ≈ refractometer_final_gravity(TerrillCubic(), 12u"Brix", 6.5u"Brix")
    @test r.original_text == format(s, r.original_gravity) && r.final_text == format(s, r.final_gravity)
    @test r.model == "TerrillCubic"
    @test refractometer_gravity(s, 12u"Brix"; wcf = 1.0) ≈ uconvert(u"°P", 12u"Brix")
    @test state(s) == doc && length(s.history.undo) == h     # nothing stored, nothing undoable

    # the model of the session, chosen by its index
    apply!(s, set_model(s, :refractometer, 2))
    @test models(s).refractometer == TerrillLinear()
    @test refractometer(s, "12", "6.5 Brix").final_gravity ≈
          refractometer_final_gravity(TerrillLinear(), 12u"Brix", 6.5u"Brix")
    @test describe(SetModels(models(s))) == "Use the models refractometer TerrillLinear"
    undo!(s)
    @test refractometer(s, "12").model == "TerrillCubic"

    # readings left empty give no gravity; text that is not a reading is refused
    r = refractometer(s, "12")
    @test r.original_gravity !== nothing && r.final_gravity === nothing && r.final_text == ""
    r = refractometer(s, "", "")
    @test r.initial === nothing && r.original_gravity === nothing && r.original_text == ""
    @test refractometer(s, "", "6").final_gravity === nothing
    @test_throws ArgumentError refractometer(s, "twelve")
end
