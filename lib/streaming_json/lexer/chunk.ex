defmodule StreamingJSON.Lexer.Chunk do
  import Bitwise, only: [<<<: 2, |||: 2]

  @type t :: %__MODULE__{
          phase: :scan | :escape | :unicode,
          hex_digits: nil | [non_neg_integer()],
          high_surrogate: nil | integer()
        }

  defstruct [:phase, :hex_digits, :high_surrogate]

  def lex(input) do
    scan(input, 0, {input, []})
  end

  def lex(%__MODULE__{phase: :scan}, input) do
    scan(input, 0, {input, []})
  end

  def lex(%__MODULE__{phase: :escape}, input) do
    escape(input, [])
  end

  def lex(%__MODULE__{phase: :unicode} = state, input) do
    unicode(input, state.hex_digits, state.high_surrogate, [])
  end

  defp scan(<<?", rest::binary>>, len, {input, chunks}) do
    {:ok, rest, to_value(input, len, chunks)}
  end

  defp scan(<<?\\, rest::binary>>, len, {input, chunks}) do
    escape(rest, [chunks, binary_part(input, 0, len)])
  end

  defp scan(<<0::1, char::7, rest::binary>>, len, state) when char > 0x1F do
    scan(rest, len + 1, state)
  end

  defp scan(<<0b110::3, _::13, rest::binary>>, len, state) do
    scan(rest, len + 2, state)
  end

  defp scan(<<0b1110::4, _::20, rest::binary>>, len, state) do
    scan(rest, len + 3, state)
  end

  defp scan(<<0b11110::5, _::27, rest::binary>>, len, state) do
    scan(rest, len + 4, state)
  end

  defp scan(<<byte, _::binary>>, _, _) do
    {:error, {:invalid_byte, byte}}
  end

  defp scan("", len, {input, chunks}) do
    {:eof, %__MODULE__{phase: :scan}, to_value(input, len, chunks)}
  end

  defp escape(<<?", rest::binary>>, chunks) do
    scan(rest, 0, {rest, [chunks, ?"]})
  end

  defp escape(<<?\\, rest::binary>>, chunks) do
    scan(rest, 0, {rest, [chunks, ?\\]})
  end

  defp escape(<<?/, rest::binary>>, chunks) do
    scan(rest, 0, {rest, [chunks, ?/]})
  end

  defp escape(<<?b, rest::binary>>, chunks) do
    scan(rest, 0, {rest, [chunks, ?\b]})
  end

  defp escape(<<?f, rest::binary>>, chunks) do
    scan(rest, 0, {rest, [chunks, ?\f]})
  end

  defp escape(<<?n, rest::binary>>, chunks) do
    scan(rest, 0, {rest, [chunks, ?\n]})
  end

  defp escape(<<?r, rest::binary>>, chunks) do
    scan(rest, 0, {rest, [chunks, ?\r]})
  end

  defp escape(<<?t, rest::binary>>, chunks) do
    scan(rest, 0, {rest, [chunks, ?\t]})
  end

  defp escape(<<?u, rest::binary>>, chunks) do
    unicode(rest, [], nil, chunks)
  end

  defp escape("", chunks) do
    {:eof, %__MODULE__{phase: :escape}, :erlang.iolist_to_binary(chunks)}
  end

  defp escape(<<byte, _::binary>>, _) do
    {:error, {:invalid_byte, byte}}
  end

  defp unicode(<<?\\, rest::binary>>, [], hi, chunks) when is_integer(hi) do
    unicode(rest, [?\\], hi, chunks)
  end

  defp unicode(<<?u, rest::binary>>, [?\\], hi, chunks) when is_integer(hi) do
    unicode(rest, [], hi, chunks)
  end

  defp unicode(<<?", _::binary>>, digits, _hi, _chunks) when length(digits) < 4 do
    {:error, :unexpected_end}
  end

  defp unicode(<<byte, rest::binary>>, digits, hi, chunks) when length(digits) < 4 do
    unicode(rest, [byte | digits], hi, chunks)
  end

  defp unicode(input, [d4, d3, d2, d1], hi, chunks) do
    case {hi, hex_digits_to_int(d1, d2, d3, d4)} do
      {nil, lo} when lo in 0xD800..0xDBFF ->
        unicode(input, [], lo, chunks)

      {nil, codepoint} when is_integer(codepoint) and codepoint not in 0xD800..0xDFFF ->
        scan(input, 0, {input, [chunks, <<codepoint::utf8>>]})

      {hi, lo} when is_integer(hi) and lo in 0xDC00..0xDFFF ->
        codepoint = 0x10000 + ((hi - 0xD800) <<< 10) + (lo - 0xDC00)
        scan(input, 0, {input, [chunks, <<codepoint::utf8>>]})

      _ ->
        {:error, {:unexpected_sequence, <<"\\u", d1, d2, d3, d4>>}}
    end
  end

  defp unicode("", digits, hi, chunks) do
    {:eof, %__MODULE__{phase: :unicode, hex_digits: digits, high_surrogate: hi},
     :erlang.iolist_to_binary(chunks)}
  end

  defp to_value(input, len, chunks) do
    :erlang.iolist_to_binary([chunks | binary_part(input, 0, len)])
  end

  defp hex_digits_to_int(d1, d2, d3, d4) do
    with i1 when is_integer(i1) <- hex_digit(d1),
         i2 when is_integer(i2) <- hex_digit(d2),
         i3 when is_integer(i3) <- hex_digit(d3),
         i4 when is_integer(i4) <- hex_digit(d4) do
      i1 <<< 12 ||| i2 <<< 8 ||| i3 <<< 4 ||| i4
    end
  end

  defp hex_digit(c) when c in ?0..?9, do: c - ?0
  defp hex_digit(c) when c in ?a..?f, do: c - ?a + 10
  defp hex_digit(c) when c in ?A..?F, do: c - ?A + 10
  defp hex_digit(_), do: :error
end
