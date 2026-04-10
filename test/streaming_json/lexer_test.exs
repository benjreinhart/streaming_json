defmodule StreamingJSON.LexerTest do
  use ExUnit.Case

  alias StreamingJSON.Lexer

  describe "lexing strings" do
    test "supports complete strings" do
      assert {_state, tokens} = Lexer.lex(~s|"Some input"|)
      assert [:start_string, "Some input", :end_string] = tokens
    end

    test "supports incomplete strings" do
      assert {state, [:start_string, "Some"]} = Lexer.lex(~s|"Some|)
      assert {_state, [" input", :end_string]} = Lexer.lex(state, ~s| input"|)
    end

    test "does not emit empty chunks" do
      assert {_state, [:start_string, :end_string]} = Lexer.lex(~s|""|)

      assert {state, [:start_string]} = Lexer.lex(~s|"|)
      assert {_state, [:end_string]} = Lexer.lex(state, ~s|"|)

      assert {state, [:start_string]} = Lexer.lex(~s|"|)
      assert {state, ["Some in"]} = Lexer.lex(state, ~s|Some in|)
      assert {state, ["put"]} = Lexer.lex(state, ~s|put|)
      assert {_state, [:end_string]} = Lexer.lex(state, ~s|"|)
    end

    test "supports multi-byte utf8 characters" do
      assert {_state, [:start_string, "héllo", :end_string]} = Lexer.lex(~s|"héllo"|)
      assert {_state, [:start_string, "😀💩", :end_string]} = Lexer.lex(~s|"😀💩"|)
    end

    test "supports escape sequences" do
      # \" — quotation mark
      assert {_state, [:start_string, <<?a, ?", ?b>>, :end_string]} =
               Lexer.lex(~s|"a\\"b"|)

      # \\ — backslash
      assert {_state, [:start_string, <<?a, ?\\, ?b>>, :end_string]} =
               Lexer.lex(~s|"a\\\\b"|)

      # \/ — forward slash
      assert {_state, [:start_string, <<?a, ?/, ?b>>, :end_string]} =
               Lexer.lex(~s|"a\\/b"|)

      # \b — backspace
      assert {_state, [:start_string, <<?a, ?\b, ?b>>, :end_string]} =
               Lexer.lex(~s|"a\\bb"|)

      # \f — form feed
      assert {_state, [:start_string, <<?a, ?\f, ?b>>, :end_string]} =
               Lexer.lex(~s|"a\\fb"|)

      # \n — newline
      assert {_state, [:start_string, <<?a, ?\n, ?b>>, :end_string]} =
               Lexer.lex(~s|"a\\nb"|)

      # \r — carriage return
      assert {_state, [:start_string, <<?a, ?\r, ?b>>, :end_string]} =
               Lexer.lex(~s|"a\\rb"|)

      # \t — tab
      assert {_state, [:start_string, <<?a, ?\t, ?b>>, :end_string]} =
               Lexer.lex(~s|"a\\tb"|)
    end

    test "supports strings split inside an escape sequence" do
      # \" — quotation mark
      assert {state, [:start_string, "a"]} = Lexer.lex(~s|"a\\|)
      assert {_state, [<<?", ?b>>, :end_string]} = Lexer.lex(state, ~s|"b"|)

      # \\ — backslash
      assert {state, [:start_string, "a"]} = Lexer.lex(~s|"a\\|)
      assert {_state, [<<?\\, ?b>>, :end_string]} = Lexer.lex(state, ~s|\\b"|)

      # \/ — forward slash
      assert {state, [:start_string, "a"]} = Lexer.lex(~s|"a\\|)
      assert {_state, [<<?/, ?b>>, :end_string]} = Lexer.lex(state, ~s|/b"|)

      # \b — backspace
      assert {state, [:start_string, "a"]} = Lexer.lex(~s|"a\\|)
      assert {_state, [<<?\b, ?b>>, :end_string]} = Lexer.lex(state, ~s|bb"|)

      # \f — form feed
      assert {state, [:start_string, "a"]} = Lexer.lex(~s|"a\\|)
      assert {_state, [<<?\f, ?b>>, :end_string]} = Lexer.lex(state, ~s|fb"|)

      # \n — newline
      assert {state, [:start_string, "a"]} = Lexer.lex(~s|"a\\|)
      assert {_state, [<<?\n, ?b>>, :end_string]} = Lexer.lex(state, ~s|nb"|)

      # \r — carriage return
      assert {state, [:start_string, "a"]} = Lexer.lex(~s|"a\\|)
      assert {_state, [<<?\r, ?b>>, :end_string]} = Lexer.lex(state, ~s|rb"|)

      # \t — tab
      assert {state, [:start_string, "a"]} = Lexer.lex(~s|"a\\|)
      assert {_state, [<<?\t, ?b>>, :end_string]} = Lexer.lex(state, ~s|tb"|)
    end

    test "fails on invalid escape sequences" do
      assert {:error, {:invalid_byte, 10}} = Lexer.lex(~s|"a\nb"|)
    end

    test "supports unicode escape sequences" do
      assert {_state, [:start_string, <<?a, ?A, ?b>>, :end_string]} =
               Lexer.lex(~s|"a\\u0041b"|)

      assert {_state, [:start_string, "aéb", :end_string]} =
               Lexer.lex(~s|"a\\u00E9b"|)

      assert {_state, [:start_string, "a❤b", :end_string]} =
               Lexer.lex(~s|"a\\u2764b"|)
    end

    test "fails on invalid unicode escape sequences" do
      # invalid hex digits
      assert {:error, {:unexpected_sequence, "\\uTABC"}} = Lexer.lex(~s|"a\\uTABC"|)

      # low surrogate without high surrogate first
      assert {:error, {:unexpected_sequence, "\\uDC00"}} = Lexer.lex(~s|"a\\uDC00"|)

      # low surrogate first with high surrogate second
      assert {:error, {:unexpected_sequence, "\\uDC00"}} = Lexer.lex(~s|"a\\uDC00\\uD800"|)

      # high surrogate followed by another high surrogate
      assert {:error, {:unexpected_sequence, "\\uD800"}} = Lexer.lex(~s|"a\\uD800\\uD800"|)
    end

    test "fails on incomplete unicode escape sequences" do
      # string ends before unicode escape is complete
      assert {:error, :unexpected_end} = Lexer.lex(~s|"a\\u12"|)

      # string ends before a low surrogate escape is provided
      assert {:error, :unexpected_end} = Lexer.lex(~s|"a\\uD83D"|)
    end

    test "supports partial unicode escape sequences" do
      Enum.each(
        [
          {~s|"a\\u|, ~s|2764b"|},
          {~s|"a\\u2|, ~s|764b"|},
          {~s|"a\\u27|, ~s|64b"|},
          {~s|"a\\u276|, ~s|4b"|}
        ],
        fn {left, right} ->
          assert {state, [:start_string, "a"]} = Lexer.lex(left)
          assert {_state, ["❤b", :end_string]} = Lexer.lex(state, right)
        end
      )
    end

    test "does not emit chunks until a split unicode escape is complete" do
      assert {state, [:start_string]} = Lexer.lex(~s|"\\u|)
      assert {state, []} = Lexer.lex(state, "2")
      assert {state, []} = Lexer.lex(state, "7")
      assert {state, []} = Lexer.lex(state, "6")
      assert {_state, ["❤", :end_string]} = Lexer.lex(state, ~s|4"|)
    end

    test "supports unicode escape sequences with surrogate pairs" do
      assert {_state, [:start_string, "a😀b", :end_string]} =
               Lexer.lex(~s|"a\\uD83D\\uDE00b"|)

      assert {_state, [:start_string, "a𐍈b", :end_string]} =
               Lexer.lex(~s|"a\\uD800\\uDF48b"|)

      assert {_state, [:start_string, "a💩b", :end_string]} =
               Lexer.lex(~s|"a\\uD83D\\uDCA9b"|)
    end

    test "supports surrogate pairs split across chunk boundaries" do
      Enum.each(
        [
          {~s|"a\\uD83D|, ~s|\\uDE00b"|},
          {~s|"a\\uD83D\\|, ~s|uDE00b"|}
        ],
        fn {left, right} ->
          assert {state, [:start_string, "a"]} = Lexer.lex(left)
          assert {_state, ["😀b", :end_string]} = Lexer.lex(state, right)
        end
      )
    end

    test "does not emit chunks until a split low surrogate escape is complete" do
      assert {state, [:start_string]} = Lexer.lex(~s|"\\uD83D|)
      assert {state, []} = Lexer.lex(state, "\\")
      assert {state, []} = Lexer.lex(state, "u")
      assert {state, []} = Lexer.lex(state, "D")
      assert {state, []} = Lexer.lex(state, "E")
      assert {state, []} = Lexer.lex(state, "0")
      assert {_state, ["😀", :end_string]} = Lexer.lex(state, ~s|0"|)
    end
  end

  describe "lexing numbers" do
    test "supports integers" do
      assert {state, []} = Lexer.lex("0")
      assert {_state, [0]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("-0")
      assert {_state, [0]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("1")
      assert {_state, [1]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("-1")
      assert {_state, [-1]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("81762")
      assert {_state, [81762]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("-81762")
      assert {_state, [-81762]} = Lexer.flush(state)
    end

    test "supports decimals" do
      assert {state, []} = Lexer.lex("0.0")
      assert {_state, [+0.0]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("-0.0")
      assert {_state, [-0.0]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("0.1")
      assert {_state, [0.1]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("-0.1")
      assert {_state, [-0.1]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("123.456")
      assert {_state, [123.456]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("-123.456")
      assert {_state, [-123.456]} = Lexer.flush(state)
    end

    test "supports integers split across chunks" do
      assert {state, []} = Lexer.lex("1")
      assert {state, []} = Lexer.lex(state, "23")
      assert {_state, [123]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("-")
      assert {state, []} = Lexer.lex(state, "1")
      assert {state, []} = Lexer.lex(state, "23")
      assert {_state, [-123]} = Lexer.flush(state)
    end

    test "supports decimals split across chunks" do
      assert {state, []} = Lexer.lex("0")
      assert {state, []} = Lexer.lex(state, ".")
      assert {state, []} = Lexer.lex(state, "123")
      assert {_state, [0.123]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("-0.")
      assert {state, []} = Lexer.lex(state, "1")
      assert {state, []} = Lexer.lex(state, "23")
      assert {_state, [-0.123]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("12")
      assert {state, []} = Lexer.lex(state, "3.")
      assert {state, []} = Lexer.lex(state, "456")
      assert {_state, [123.456]} = Lexer.flush(state)
    end

    test "does not allow leading zeros" do
      assert {:error, {:invalid_byte, 49}} = Lexer.lex("01")
      assert {:error, {:invalid_byte, 49}} = Lexer.lex("-01")
      assert {:error, {:invalid_byte, 49}} = Lexer.lex("-01.123")

      assert {state, []} = Lexer.lex("0")
      assert {:error, {:invalid_byte, 49}} = Lexer.lex(state, "1")
    end

    test "invalid signs" do
      assert {:error, {:invalid_byte, 43}} = Lexer.lex("+1")
      assert {:error, {:invalid_byte, 45}} = Lexer.lex("--0")

      assert {state, []} = Lexer.lex("-")
      assert {:error, {:invalid_byte, 45}} = Lexer.lex(state, "-0")
    end

    test "invalid decimal points" do
      assert {state, []} = Lexer.lex("1.")
      assert {:error, {:invalid_byte, 46}} = Lexer.lex(state, ".0")

      assert {:error, {:invalid_byte, 46}} = Lexer.lex("-.")
    end

    test "calling flush on unfinished numbers" do
      assert {state, []} = Lexer.lex("-")
      assert {:error, :unexpected_end} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("-0.")
      assert {:error, :unexpected_end} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("-0.123e")
      assert {:error, :unexpected_end} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("-0.123E")
      assert {:error, :unexpected_end} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("-0.123e+")
      assert {:error, :unexpected_end} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("-0.123e-")
      assert {:error, :unexpected_end} = Lexer.flush(state)
    end

    test "supports exponent notation" do
      assert {state, []} = Lexer.lex("1e2")
      assert {_state, [100.0]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("1E2")
      assert {_state, [100.0]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("1.2e3")
      assert {_state, [1200.0]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("-1e-2")
      assert {_state, [-0.01]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("0e1")
      assert {_state, [+0.0]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("0E+1")
      assert {_state, [+0.0]} = Lexer.flush(state)
    end

    test "supports incomplete exponent numbers across chunks" do
      assert {state, []} = Lexer.lex("1e")
      assert {state, []} = Lexer.lex(state, "2")
      assert {_state, [100.0]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("-")
      assert {state, []} = Lexer.lex(state, "1e")
      assert {state, []} = Lexer.lex(state, "+")
      assert {state, []} = Lexer.lex(state, "2")
      assert {_state, [-100.0]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("1E")
      assert {state, []} = Lexer.lex(state, "+")
      assert {state, []} = Lexer.lex(state, "2")
      assert {_state, [100.0]} = Lexer.flush(state)

      assert {state, []} = Lexer.lex("1E")
      assert {state, []} = Lexer.lex(state, "-")
      assert {state, []} = Lexer.lex(state, "0")
      assert {_state, [1.0]} = Lexer.flush(state)
    end
  end

  describe "lexing literals" do
    test "supports complete literals" do
      assert {_state, [true]} = Lexer.lex("true")
      assert {_state, [false]} = Lexer.lex("false")
      assert {_state, [nil]} = Lexer.lex("null")
    end

    test "supports incomplete literals across chunks" do
      assert {state, []} = Lexer.lex("tru")
      assert {_state, [true]} = Lexer.lex(state, "e")

      assert {state, []} = Lexer.lex("fal")
      assert {_state, [false]} = Lexer.lex(state, "se")

      assert {state, []} = Lexer.lex("nu")
      assert {_state, [nil]} = Lexer.lex(state, "ll")
    end
  end

  test "invalid characters" do
    assert {:error, {:invalid_byte, 97}} = Lexer.lex("a")
    assert {:error, {:invalid_byte, 46}} = Lexer.lex(".")
  end

  test "complete example" do
    assert {_state, tokens} = Lexer.lex(~s|{}|)
    assert [:start_object, :end_object] = tokens

    assert {_state, tokens} =
             Lexer.lex("""
             {
               "key": "value",
               "bool": false,
               "list": [1, null, -3.0e2],
               "nested": {
                 "a": true,
                 "b": [{"name": "Alice"}, {"name": "Bob"}]
               }
             }
             """)

    assert [
             :start_object,
             :start_string,
             "key",
             :end_string,
             :colon,
             :start_string,
             "value",
             :end_string,
             :comma,
             :start_string,
             "bool",
             :end_string,
             :colon,
             false,
             :comma,
             :start_string,
             "list",
             :end_string,
             :colon,
             :start_array,
             1,
             :comma,
             nil,
             :comma,
             -300.0,
             :end_array,
             :comma,
             :start_string,
             "nested",
             :end_string,
             :colon,
             :start_object,
             :start_string,
             "a",
             :end_string,
             :colon,
             true,
             :comma,
             :start_string,
             "b",
             :end_string,
             :colon,
             :start_array,
             :start_object,
             :start_string,
             "name",
             :end_string,
             :colon,
             :start_string,
             "Alice",
             :end_string,
             :end_object,
             :comma,
             :start_object,
             :start_string,
             "name",
             :end_string,
             :colon,
             :start_string,
             "Bob",
             :end_string,
             :end_object,
             :end_array,
             :end_object,
             :end_object
           ] = tokens
  end
end
