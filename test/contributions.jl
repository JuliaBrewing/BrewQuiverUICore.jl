# What each lot contributes to a product.

@testset "Lot contributions" begin
    s = Session(BrewQuiverUICore.template("single batch"))
    cs = lot_contributions(s, :beer)
    @test [c.label for c in cs] == [n for n in nodes(quiver(s)) if isempty(predecessors(quiver(s), n))]
    by = Dict(c.label => c for c in cs)
    n = node_summary(s, :beer)

    # the shares add up to the product, the points to its original gravity, the IBU to its own
    @test sum(skipmissing(c.gravity for c in cs)) ≈ 1
    @test sum(skipmissing(c.color for c in cs)) ≈ 1
    @test sum(skipmissing(c.bitterness for c in cs)) ≈ 1
    @test sum(skipmissing(c.gravity_points for c in cs)) ≈ 1000 * (ustrip(u"sg", n.original_gravity) - 1)
    @test sum(skipmissing(c.ibu for c in cs)) ≈ n.ibu

    # a measure is missing, with no text, where it does not apply to the lot
    @test by[:pale].bitterness === missing && by[:pale].ibu === missing && by[:pale].bitterness_text == ""
    @test by[:cascade].gravity === missing && by[:cascade].color === missing && by[:cascade].color_text == ""
    @test all(x === missing for x in (by[:strike_water].gravity, by[:strike_water].color, by[:strike_water].bitterness))
    @test by[:yeast].gravity_text == by[:yeast].color_text == by[:yeast].bitterness_text == ""
    # (a fermentable that gives nothing to the product shows a zero, not a blank)
    @test by[:priming_sugar].gravity == 0 && by[:priming_sugar].gravity_text == "0% · 0.0 points"

    # the texts
    @test by[:pale].gravity_text == format(100 * by[:pale].gravity; digits = 0) * "% · " *
                                    format(by[:pale].gravity_points; digits = 1) * " points"
    @test by[:cascade].bitterness_text == "100% · " * format(ustrip(n.ibu); digits = 1) * " IBU"
    @test by[:crystal].color_text == format(100 * by[:crystal].color; digits = 0) * "%"

    # as BrewQuiver works them out
    x = Dict(c.lot => c for c in contributions(result(s), quiver(s), :beer))
    @test by[:crystal].color == x[:crystal].color_share && by[:pale].gravity == x[:pale].extract_share

    # in a parti-gyle, each beer has its own
    p = Session(BrewQuiverUICore.template("parti-gyle"))
    for beer in (:beer1, :beer2)
        bs = lot_contributions(p, beer)
        b = node_summary(p, beer)
        @test sum(skipmissing(c.gravity_points for c in bs)) ≈ 1000 * (ustrip(u"sg", b.original_gravity) - 1)
        @test sum(skipmissing(c.ibu for c in bs)) ≈ b.ibu
    end
    @test only(c for c in lot_contributions(p, :beer1) if c.label === :pale).gravity_points >
          only(c for c in lot_contributions(p, :beer2) if c.label === :pale).gravity_points

    @test_throws ArgumentError lot_contributions(s, :nothing)
end
