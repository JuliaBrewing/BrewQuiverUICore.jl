# Parsing what users type: the inverse of format.

@testset "Parsing values" begin
    @test parse_value("4.8 kg") == 4.8u"kg" && parse_value("4.8kg") == 4.8u"kg"
    @test parse_value("1.050 sg") == 1.05u"sg"
    @test parse_value("95%") == 95.0u"percent"
    @test parse_value("70 min") == 70.0u"minute"
    @test parse_value("4 L/h") == 4.0u"L/hr"
    @test parse_value("0.10 1/h") == 0.1u"hr^-1"
    @test parse_value("80 °C") == 80.0u"°C" && parse_value("80°C") == 80.0u"°C"
    @test parse_value("14 days") == 14.0u"d"
    @test parse_value("1.5 L/min") == 1.5u"L/minute"
    @test parse_value("2") === 2.0 && parse_value(".5") === 0.5 && parse_value("-1") === -1.0
    @test parse_value("1e-3 kg") == 0.001u"kg"
    @test all(parse_value(t) === nothing for t in ("", "  ", "-", "–", "nothing", "None"))
    @test parse_value("true") === true && parse_value("FALSE") === false
    @test parse_value("10 min remaining") == Remaining(10u"minute")
    @test parse_value("at 70 min") == At(70u"minute")
    @test parse_value("3 d remaining") == Remaining(3u"d")
    for bad in ("abc", "4 furlongs", "at 5 kg", "5 kg remaining", "1.2.3 kg")
        @test_throws ArgumentError parse_value(bad)
    end
    # it reads what format writes
    for x in (1.0523u"sg", 23.14u"L", 0.25u"L", 4.5u"kg", 0.3u"kg", 5.23u"percent", 34.6u"IBU",
              8.43u"SRM", 67u"°C", 60.0u"minute", 14.0u"d", 2.4u"volsCO2", 150.0u"mg/L", 1.0u"L/kg",
              4.0u"L/hr", 0.1u"hr^-1", 1.5u"L/minute", 12.0u"°P", Remaining(10u"minute"), At(70u"minute"))
        y = parse_value(format(x))
        x isa Unitful.Quantity ? (@test y ≈ x rtol = 0.02) : (@test y == x)   # (as rounded)
    end
    # a number without a unit, in the unit given, or that of the value it replaces
    @test parse_value("25"; unit = u"L") == 25u"L"
    @test parse_value("2500 mL"; unit = u"L") == 2500u"mL"           # a unit typed is kept
    @test parse_value("25", 27.0u"L") == 25u"L"
    @test parse_value("2500", 27.0u"L") == 2500u"L"                  # no guessing
    @test parse_value("25L", 27.0u"L") == 25u"L"
    @test parse_value("250", 0.3u"kg") == 250u"g"                    # as it is shown: 300 g
    @test parse_value("5", 4.5u"kg") == 5u"kg"
    @test parse_value("72", 75.0u"°C") == 72u"°C"
    @test parse_value("90", 95.0u"percent") == 90u"percent"
    @test parse_value("70", 60.0u"minute") == 70u"minute"
    @test parse_value("5 remaining", Remaining(10u"minute")) == Remaining(5u"minute")
    @test parse_value("at 55", At(70u"minute")) == At(55u"minute")
    @test parse_value("2", 1.0) === 2.0                               # a count stays a number
    @test parse_value("2", nothing) === 2.0
    @test parse_value("", 27.0u"L") === nothing
    @test input_unit(0.3u"kg") == u"g" && input_unit(Remaining(10u"minute")) == u"minute"
    @test input_unit(1.0) === nothing && input_unit(nothing) === nothing
    s2 = batch_session()
    apply!(s2, SetAmount(:strike_water, parse_value("17", volume(quiver(s2)[:strike_water].initial))))
    @test volume(quiver(s2)[:strike_water].initial) ≈ 17u"L"

    # aliases of the units with symbols hard to type, and those brewers write otherwise
    @test parse_value("180F") == 180u"°F" && parse_value("70 C") == 70u"°C"
    @test parse_value("70c") == 70u"°C" && parse_value("70 ºC") == 70u"°C" && parse_value("70 degC") == 70u"°C"
    @test parse_value("12 P") == 12u"°P" && parse_value("12 plato") == 12u"°P"
    @test parse_value("1.050 SG") == 1.05u"sg" && parse_value("15 brix") == 15u"Brix"
    @test parse_value("8 srm") == 8u"SRM" && parse_value("20 ebc") == 20u"EBC" && parse_value("60 lovibond") == 60u"°L"
    @test parse_value("30 ibu") == 30u"IBU" && parse_value("2.4 vol") == parse_value("2.4 vols") == 2.4u"volsCO2"
    @test parse_value("10 lbs") == 10u"lb" && parse_value("150 ppm") == 150u"mg/L"
    @test parse_value("72", 75.0u"°C") == 72u"°C"

    # what is typed of the wrong kind is refused, when the command is made or applied, with a
    # CommandError: never another error
    s3 = batch_session()
    wrong = Any[nothing, true, 70u"m", 3u"kg", Remaining(5u"minute"), "text"]
    makers = [v -> SetTemperature(:strike_water, v), v -> SetAmount(:pale, v), v -> SetAmount(:strike_water, v),
              v -> SetArrowField(:kettle, :wort, 1, :stand_temperature, v),
              v -> SetEquipmentField(:kettle, :capacity, v)]
    for v in wrong, (i, make) in enumerate(makers)
        v === nothing && i ≥ 4 && continue                         # (nothing: back to the default)
        v isa Unitful.Mass && i in (2, 3) && continue              # (a mass of malt or of water)
        @test_throws CommandError apply!(s3, make(v))
    end
    @test isbrewed(s3) && isempty(history(s3))
    # the commands are concretely typed
    @test isconcretetype(typeof(SetTemperature(:w, 70.0u"°C"))) && isconcretetype(typeof(SetAmount(:p, 2.0)))
    @test isconcretetype(typeof(SetArrowField(:a, :b, 1, :time, 60.0u"minute")))

    # into commands
    s = batch_session()
    apply!(s, SetArrowField(:mash, :rested, 1, :conversion, parse_value("90%")))
    @test quiver(s)[:mash => :rested, 1].conversion ≈ 0.9
    apply!(s, SetArrowField(:cascade, :kettle, 2, :timing, parse_value("at 55 min")))
    @test quiver(s)[:cascade => :kettle, 2].timing == At(55u"minute")
    apply!(s, SetAmount(:pale, parse_value("4.6 kg")))
    @test amount(s, :pale) ≈ 4.6u"kg"
end

@testset "Parsing in place of a value of a known type" begin
    # the value of the type of what it replaces, converted to its unit
    @test parse_as("25", 27.0u"L") === 25.0u"L"
    @test parse_as("2500 mL", 27.0u"L") === 2.5u"L"
    @test parse_as("6 gal", 27.0u"L") ≈ 6u"gal" && parse_as("6 gal", 27.0u"L") isa typeof(1.0u"L")
    @test parse_as("25L", 27.0u"L") === 25.0u"L" && parse_as(".5 l", 27.0u"L") === 0.5u"L"
    @test parse_as("1.5e1 L", 27.0u"L") === 15.0u"L"
    @test parse_as("250", 0.3u"kg") === 0.25u"kg"                      # (in g: as shown)
    @test parse_as("70 C", 66.0u"°C") ≈ 70u"°C" && parse_as("158F", 66.0u"°C") ≈ 70u"°C"
    @test parse_as("12 plato", 1.050u"sg") ≈ 1.0484u"sg" rtol = 1e-4      # (gravities through the equivalence)
    @test parse_as("4 L/h", 1.0u"L/hr") === 4.0u"L/hr" && parse_as("0.1 1/h", 1.0u"hr^-1") === 0.1u"hr^-1"
    @test parse_as("150 ppm", 1.0u"mg/L") === 150.0u"mg/L"
    @test parse_as("", 1.0u"L") === nothing && parse_as("–", 1.0u"L") === nothing
    @test_throws ArgumentError parse_as("abc", 27.0u"L")
    @test_throws ArgumentError parse_as("5 parsecs", 27.0u"L")
    @test_throws ArgumentError parse_as("5 kg", 27.0u"L")              # (not a volume)
    # with the preferences of a session: a number without a unit in the unit shown
    s = Session(Quiver(); units = UnitPreferences(; volume = u"gal", fermentable = u"lb"))
    @test parse_as(s, "6", 27.0u"L") ≈ 6u"gal"
    @test parse_as(s, "20 L", 27.0u"L") === 20.0u"L"
    @test parse_as(s, "10", 4.5u"kg"; role = :fermentable) ≈ 4.5359u"kg" rtol = 1e-4
    @test parse_as(Session(Quiver()), "25", 27.0u"L") === 25.0u"L"
    # the numbers as Base reads them, without its parsing (a C call)
    for t in ("0", "0.0", "007", "1e-3", "-2.5", "+3", ".5", "123456789012345", "0.000795534266988229",
              "1.0523", "6.02e23", "1.7976931348623157e308")
        @test first(BrewQuiverUICore._read_number(t)) === parse(Float64, t)
    end
    @test BrewQuiverUICore._read_number(".") === nothing && BrewQuiverUICore._read_number("kg") === nothing
end
