defmodule StreamingJSON.Lexer.Literal do
  @type t :: %__MODULE__{value: nil | true | false, prev: byte()}

  defstruct [:value, :prev]

  def lex(<<"null", rest::binary>>), do: {:ok, nil, rest}
  def lex(<<"true", rest::binary>>), do: {:ok, true, rest}
  def lex(<<"false", rest::binary>>), do: {:ok, false, rest}
  def lex(<<?n, rest::binary>>), do: lex_null(?n, rest)
  def lex(<<?t, rest::binary>>), do: lex_true(?t, rest)
  def lex(<<?f, rest::binary>>), do: lex_false(?f, rest)

  def lex(%__MODULE__{value: nil, prev: prev}, input), do: lex_null(prev, input)
  def lex(%__MODULE__{value: true, prev: prev}, input), do: lex_true(prev, input)
  def lex(%__MODULE__{value: false, prev: prev}, input), do: lex_false(prev, input)

  defp lex_null(?n, <<?u, rest::binary>>), do: lex_null(?u, rest)
  defp lex_null(?u, <<?l, rest::binary>>), do: lex_null(?l, rest)
  defp lex_null(?l, <<?l, rest::binary>>), do: {:ok, nil, rest}
  defp lex_null(prev, ""), do: %__MODULE__{value: nil, prev: prev}
  defp lex_null(_, <<byte, _::binary>>), do: {:error, {:invalid_byte, byte}}

  defp lex_true(?t, <<?r, rest::binary>>), do: lex_true(?r, rest)
  defp lex_true(?r, <<?u, rest::binary>>), do: lex_true(?u, rest)
  defp lex_true(?u, <<?e, rest::binary>>), do: {:ok, true, rest}
  defp lex_true(prev, ""), do: %__MODULE__{value: true, prev: prev}
  defp lex_true(_, <<byte, _::binary>>), do: {:error, {:invalid_byte, byte}}

  defp lex_false(?f, <<?a, rest::binary>>), do: lex_false(?a, rest)
  defp lex_false(?a, <<?l, rest::binary>>), do: lex_false(?l, rest)
  defp lex_false(?l, <<?s, rest::binary>>), do: lex_false(?s, rest)
  defp lex_false(?s, <<?e, rest::binary>>), do: {:ok, false, rest}
  defp lex_false(prev, ""), do: %__MODULE__{value: false, prev: prev}
  defp lex_false(_, <<byte, _::binary>>), do: {:error, {:invalid_byte, byte}}
end
