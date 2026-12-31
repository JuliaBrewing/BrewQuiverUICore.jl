# The form of the ingredient of a lot.

@testset "Lot forms" begin
    s = Session(BrewQuiverUICore.template("single batch"))
    @test [lot_form(s, n) for n in (:pale, :strike_water, :cascade, :yeast, :priming_sugar)] ==
          [:grain, :water, :pellet, :dry, :sugar]
    @test lot_form(s, :beer) === :none                   # not a lot
    @test all(c.form === lot_form(s, c.label) for c in lot_contributions(s, :beer))
    @test_throws ArgumentError lot_form(s, :nothing)

    form(x) = (t = Session(BrewQuiverUICore.template("single batch"));
               apply!(t, AddNode(:x, x)); lot_form(t, :x))
    @test form(Fermentable("Malt"; kind = :grain) => 1u"kg") === :grain
    @test form(Fermentable("Dextrose"; kind = :sugar) => 1u"kg") === :sugar
    @test form(Fermentable("DME"; kind = :dry_extract) => 1u"kg") === :sugar
    @test form(Fermentable("LME"; kind = :extract) => 1u"kg") === :extract
    @test form(Fermentable("Honey"; kind = :honey) => 1u"kg") === :extract
    @test form(Fermentable("Cherries"; kind = :fruit) => 1u"kg") === :fruit
    @test form(Fermentable("Lactose"; kind = :other) => 1u"kg") === :fermentable
    @test form(Hop("Whole"; alpha = 5u"percent", form = :leaf) => 10u"g") === :cone
    @test form(Hop("Plug"; alpha = 5u"percent", form = :plug) => 10u"g") === :cone
    @test form(Hop("Pellets"; alpha = 5u"percent", form = :pellet) => 10u"g") === :pellet
    @test form(Hop("CO2"; alpha = 50u"percent", form = :extract) => 5u"g") === :extract_hop
    @test form(Culture("Dry"; form = :dry) => 1) === :dry
    @test form(Culture("Liquid"; form = :liquid) => 1) === :slurry
    @test form(Culture("Slant"; form = :slant) => 1) === :slurry
    for (n, i) in catalog(s)
        i isa Salt && @test form(i => 4u"g") === :salt
        i isa Acid && @test form(i => 2u"mL") === :acid
    end
    @test form(water(1u"L")) === :water
    @test form(Contents()) === :none
    @test all(lot_form(s, n) in LOT_FORMS for n in nodes(quiver(s)))
end
