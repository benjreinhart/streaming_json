defmodule StreamingJSON.Lexer.Number do
  import Bitwise, only: [&&&: 2, |||: 2]

  @type phase :: :start_integer | :leading_zero | :integer | :decimal | :exp_sign | :exponent
  @type t :: %__MODULE__{phase: phase(), parts: [binary()], flags: non_neg_integer()}

  defstruct [:phase, :parts, flags: 0b00000]

  # Bit flags are used to track state surrounding the
  # integer, decimal, and exponent parts of the number.
  #
  # Integer part:
  #
  #     0b00000 - invalid integer (e.g. just a "-" has been seen)
  #     0b10000 - integer digits have been seen (considered valid)
  #
  # Decimal part (with valid integer part):
  #
  #     0b10000 - no decimal point seen
  #     0b10001 - decimal point seen, but no digits after it yet
  #     0b10011 - decimal point seen with digits after it (considered valid)
  #
  # Exponent part (with valid integer part):
  #
  #     0b10000 - no exponent seen
  #     0b10100 - exponent seen, but no digits after it yet
  #     0b11100 - exponent seen with digits after it (considered valid)
  #
  defguard is_int(flags) when flags == 0b10000
  defguard is_int_exp(flags) when (flags &&& 0b11111) == 0b11100
  defguard is_valid_dec(flags) when (flags &&& 0b10011) == 0b10011
  defguard is_valid_exp(flags) when (flags &&& 0b11100) == 0b11100

  defguard is_valid_number(flags)
           when flags == 0b10000 or flags == 0b10011 or flags == 0b11100 or flags == 0b11111

  @compile {:inline,
            [
              set_int_valid: 1,
              set_dec_seen: 1,
              set_exp_seen: 1,
              set_dec_valid: 1,
              set_exp_valid: 1
            ]}

  defp set_int_valid(flags), do: flags ||| 0b10000

  defp set_dec_seen(flags), do: flags ||| 0b0001
  defp set_exp_seen(flags), do: flags ||| 0b0100

  defp set_dec_valid(flags), do: flags ||| 0b0011
  defp set_exp_valid(flags), do: flags ||| 0b1100

  def flush(%__MODULE__{parts: [_ | _] = parts, flags: flags}) when is_valid_number(flags) do
    {:ok, to_value(:erlang.iolist_to_binary(parts), flags)}
  end

  def flush(%__MODULE__{}) do
    {:error, :unexpected_end}
  end

  def lex(<<byte, rest::binary>> = input) do
    cond do
      byte == ?- -> start_integer(rest, 1, 0b00000)
      byte == ?0 -> leading_zero(rest, 1, 0b10000)
      byte in ?1..?9 -> integer(rest, 1, 0b10000)
    end
    |> handle_result(input, nil)
  end

  def lex(%__MODULE__{phase: phase, parts: parts, flags: flags}, input) do
    case phase do
      :start_integer -> start_integer(input, 0, flags)
      :leading_zero -> leading_zero(input, 0, flags)
      :integer -> integer(input, 0, flags)
      :decimal -> decimal(input, 0, flags)
      :exp_sign -> exp_sign(input, 0, flags)
      :exponent -> exponent(input, 0, flags)
    end
    |> handle_result(input, parts)
  end

  defp start_integer(<<byte, rest::binary>>, len, flags) do
    cond do
      byte == ?0 -> leading_zero(rest, len + 1, set_int_valid(flags))
      byte in ?1..?9 -> integer(rest, len + 1, set_int_valid(flags))
      true -> {:error, {:invalid_byte, byte}}
    end
  end

  defp start_integer("", len, flags) do
    {:start_integer, len, flags}
  end

  defp leading_zero(<<byte, rest::binary>> = input, len, flags) do
    cond do
      byte == ?. -> decimal(rest, len + 1, set_dec_seen(flags))
      byte in [?e, ?E] -> exp_sign(rest, len + 1, set_exp_seen(flags))
      byte in ?0..?9 -> {:error, {:invalid_byte, byte}}
      true -> {:halt, input, len, flags}
    end
  end

  defp leading_zero("", len, flags) do
    {:leading_zero, len, flags}
  end

  defp integer(<<byte, rest::binary>> = input, len, flags) do
    cond do
      byte in ?0..?9 -> integer(rest, len + 1, set_int_valid(flags))
      byte == ?. -> decimal(rest, len + 1, set_dec_seen(flags))
      byte in [?e, ?E] -> exp_sign(rest, len + 1, set_exp_seen(flags))
      true -> {:halt, input, len, flags}
    end
  end

  defp integer("", len, flags) do
    {:integer, len, flags}
  end

  defp decimal(<<byte, rest::binary>> = input, len, flags) do
    cond do
      byte in ?0..?9 -> decimal(rest, len + 1, set_dec_valid(flags))
      byte in [?e, ?E] -> exp_sign(rest, len + 1, set_exp_seen(flags))
      is_valid_dec(flags) -> {:halt, input, len, flags}
      true -> {:error, {:invalid_byte, byte}}
    end
  end

  defp decimal("", len, flags) do
    {:decimal, len, flags}
  end

  defp exp_sign(<<byte, rest::binary>>, len, flags) do
    cond do
      byte in [?+, ?-] -> exponent(rest, len + 1, flags)
      byte in ?0..?9 -> exponent(rest, len + 1, set_exp_valid(flags))
      true -> {:error, {:invalid_byte, byte}}
    end
  end

  defp exp_sign("", len, flags) do
    {:exp_sign, len, flags}
  end

  defp exponent(<<byte, rest::binary>> = input, len, flags) do
    cond do
      byte in ?0..?9 -> exponent(rest, len + 1, set_exp_valid(flags))
      is_valid_exp(flags) -> {:halt, input, len, flags}
      true -> {:error, {:invalid_byte, byte}}
    end
  end

  defp exponent("", len, flags) do
    {:exponent, len, flags}
  end

  defp to_value(n, flags) when is_int(flags) do
    :erlang.binary_to_integer(n)
  end

  defp to_value(n, flags) when is_int_exp(flags) do
    add_decimal(n, n, 0) |> :erlang.binary_to_float()
  end

  defp to_value(n, _flags) do
    :erlang.binary_to_float(n)
  end

  defp add_decimal(original, "", _len) do
    original
  end

  defp add_decimal(original, <<c, _::binary>>, len) when c == ?e or c == ?E do
    init_slice = binary_part(original, 0, len)
    rest_slice = binary_part(original, len, byte_size(original) - len)
    :erlang.iolist_to_binary([init_slice, ".0", rest_slice])
  end

  defp add_decimal(original, <<_, rest::binary>>, len) do
    add_decimal(original, rest, len + 1)
  end

  # add_part/3 is used when we need to store a partially parsed number. In that case, it's
  # important to copy the binary part to ensure we do not retain a reference to the original
  # binary while we await the next chunk of input. The original input binary may be large and
  # we want to allow it to be garbage collected while we're waiting for the next chunk to arrive.
  defp add_part(nil, input, len) do
    [binary_part(input, 0, len) |> :binary.copy()]
  end

  defp add_part(parts, input, len) do
    [parts, binary_part(input, 0, len) |> :binary.copy()]
  end

  # In the happy path where we reach the halt condition on the first call to lex/1, we can avoid
  # binary copies, %Number{} allocations, and iolists, instead parsing the number in a single pass
  defp handle_result({:halt, rest, len, flags}, input, parts) do
    # :binary.copy/1 not needed as this reference will be eligible for GC after this function returns
    part = binary_part(input, 0, len)
    number = if is_list(parts), do: :erlang.iolist_to_binary([parts, part]), else: part
    {:ok, to_value(number, flags), rest}
  end

  defp handle_result({phase, len, flags}, input, parts) do
    %__MODULE__{phase: phase, parts: add_part(parts, input, len), flags: flags}
  end

  defp handle_result(error, _input, _parts) do
    error
  end
end
