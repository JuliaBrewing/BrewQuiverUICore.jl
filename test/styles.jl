# Beer styles: the BJCP 2021 catalog, searching it, and checking a product against a style.

@testset "Styles" begin
    @test length(BJCP_STYLES) == 110 && allunique(st.id for st in BJCP_STYLES)
    @test all(st -> st.guide == "BJCP 2021", BJCP_STYLES)
    @test isconcretetype(Style) && isconcretetype(StyleMeasure) && isconcretetype(StyleCheck)
    ipa = find_style("21A")
    @test ipa.name == "American IPA" && ipa.category == "IPA"
    @test ipa.og == (1.056u"sg", 1.070u"sg") && ipa.fg == (1.008u"sg", 1.014u"sg")
    @test ipa.abv == (5.5u"percent", 7.5u"percent") && ipa.ibu == (40.0u"IBU", 70.0u"IBU")
    @test ipa.srm == (6.0u"SRM", 14.0u"SRM")
    # the ranges are sound: min ≤ max, in the units of each
    with = [st for st in BJCP_STYLES if st.og !== missing]
    @test length(with) == 93                      # (the other 17 vary with their base style)
    @test all(st -> all(r -> r[1] ≤ r[2], (st.og, st.fg, st.abv, st.ibu, st.srm)), with)
    @test all(st -> 0.99u"sg" < st.og[1] && st.og[2] < 1.2u"sg" && st.fg[2] < st.og[2], with)
    @test find_style("IPA Argenta").og == (1.055u"sg", 1.065u"sg")   # (given in points in the source)
    @test find_style("Brett Beer").og === missing
    # finding and searching, ignoring case and accents
    @test find_style("kolsch").name == "Kölsch" && find_style("MARZEN").name == "Märzen"
    @test find_style("american ipa") === ipa
    @test_throws ArgumentError find_style("lager")                  # (several)
    @test_throws ArgumentError find_style("no such beer")
    @test_throws ArgumentError find_style("")
    @test first(search_styles("21a")) === ipa
    @test [st.id for st in search_styles("stout")][1:4] == ["15B", "15C", "16A", "16B"]
    @test all(st -> occursin("IPA", st.name) || st.category == "IPA", search_styles("ipa"))
    @test any(st -> st.name == "Gose", search_styles("European Sour"))   # (by its category)
    @test length(search_styles()) == 110 && isempty(search_styles("nothing like it"))

    # a product against a style
    s = Session(single_batch())
    c = style_check(s, :bottles, "Best Bitter")
    @test c.node === :bottles && c.style.name == "Best Bitter"
    @test [m.name for m in c.measures] == ["OG", "FG", "ABV", "IBU", "SRM"]
    @test [m.unit for m in c.measures] == ["sg", "sg", "%", "IBU", "SRM"]
    x = node_summary(s, :bottles)
    og, fg, abv_m, ibu_m, srm_m = c.measures
    @test og.value ≈ ustrip(u"sg", x.original_gravity) && fg.value ≈ ustrip(u"sg", x.gravity)
    @test abv_m.value ≈ ustrip(u"percent", x.abv) && srm_m.value ≈ ustrip(u"SRM", x.srm)
    @test (og.min, og.max) == (1.040, 1.048)
    @test all(m -> m.inside == (m.min ≤ m.value ≤ m.max), c.measures)
    @test c.fits == all(m -> m.inside, c.measures) && !c.fits      # (the batch is too strong for it)
    # a style around its own values: it fits
    around(v, d) = (v - d, v + d)
    own = Style("T1", "Test", "Tests", "test", around(x.original_gravity, 0.002u"sg"),
                around(x.gravity, 0.002u"sg"), around(x.abv, 0.5u"percent"), around(x.ibu, 5.0u"IBU"),
                around(x.srm, 1.0u"SRM"))
    @test style_check(s, :bottles, own).fits
    # no ranges, or no brew: NaN, and not inside
    b = style_check(s, :bottles, "Brett Beer")
    @test all(m -> isnan(m.min) && !m.inside, b.measures) && !b.fits
    o = style_check(Session(overdrawn()), :b, ipa)
    @test all(m -> isnan(m.value) && !m.inside, o.measures)
    @test_throws ArgumentError style_check(s, :nowhere, ipa)
end
