defmodule StreamingJSON.Lexer do
  alias StreamingJSON.Lexer.Literal
  alias StreamingJSON.Lexer.Number
  alias StreamingJSON.Lexer.Chunk

  @type t :: %__MODULE__{resume: nil | %Chunk{} | %Number{} | %Literal{}}

  defstruct resume: nil

  defguard is_whitespace(char) when char in ~c'\s\n\t\r'

  def flush(%__MODULE__{resume: %Number{} = number} = state) do
    with {:ok, value} <- Number.flush(number) do
      {%{state | resume: nil}, [value]}
    end
  end

  def flush(%__MODULE__{resume: nil} = state) do
    {state, []}
  end

  def flush(_state) do
    {:error, :unexpected_end}
  end

  def lex(input) when is_binary(input) do
    lex(%__MODULE__{}, input)
  end

  def lex(%__MODULE__{} = state, input) when is_binary(input) do
    result =
      case state.resume do
        nil ->
          do_lex(input, [])

        %Chunk{} = chunk ->
          handle_chunk([], Chunk.lex(chunk, input))

        %Number{} = number ->
          handle_number([], Number.lex(number, input))

        %Literal{} = literal ->
          handle_literal([], Literal.lex(literal, input))
      end

    with {%__MODULE__{} = state, tokens} <- result do
      {state, Enum.reverse(tokens)}
    end
  end

  defp do_lex("", tokens) do
    {%__MODULE__{resume: nil}, tokens}
  end

  defp do_lex(<<?{, rest::binary>>, tokens), do: do_lex(rest, [:start_object | tokens])
  defp do_lex(<<?}, rest::binary>>, tokens), do: do_lex(rest, [:end_object | tokens])
  defp do_lex(<<?[, rest::binary>>, tokens), do: do_lex(rest, [:start_array | tokens])
  defp do_lex(<<?], rest::binary>>, tokens), do: do_lex(rest, [:end_array | tokens])
  defp do_lex(<<?:, rest::binary>>, tokens), do: do_lex(rest, [:colon | tokens])
  defp do_lex(<<?,, rest::binary>>, tokens), do: do_lex(rest, [:comma | tokens])

  defp do_lex(<<?", rest::binary>>, tokens) do
    handle_chunk([:start_string | tokens], Chunk.lex(rest))
  end

  defp do_lex(<<char, _::binary>> = input, tokens)
       when char in ?0..?9 or char == ?- do
    handle_number(tokens, Number.lex(input))
  end

  defp do_lex(<<char, _::binary>> = input, tokens) when char in [?n, ?t, ?f] do
    handle_literal(tokens, Literal.lex(input))
  end

  defp do_lex(<<char, rest::binary>>, tokens) when is_whitespace(char) do
    skip_whitespace(rest, tokens)
  end

  defp do_lex(<<char, _rest::binary>>, _tokens) do
    {:error, {:invalid_byte, char}}
  end

  defp handle_chunk(tokens, {:ok, rest, value}) do
    tokens =
      case value do
        "" -> [:end_string | tokens]
        _ -> [:end_string, value | tokens]
      end

    do_lex(rest, tokens)
  end

  defp handle_chunk(tokens, {:eof, %Chunk{} = chunk, value}) do
    tokens =
      case value do
        "" -> tokens
        _ -> [value | tokens]
      end

    {%__MODULE__{resume: chunk}, tokens}
  end

  defp handle_chunk(_tokens, {:error, _} = error) do
    error
  end

  defp handle_number(tokens, {:ok, value, rest}) do
    do_lex(rest, [value | tokens])
  end

  defp handle_number(tokens, %Number{} = number) do
    {%__MODULE__{resume: number}, tokens}
  end

  defp handle_number(_tokens, {:error, _} = error) do
    error
  end

  defp handle_literal(tokens, {:ok, value, rest}) do
    do_lex(rest, [value | tokens])
  end

  defp handle_literal(tokens, %Literal{} = literal) do
    {%__MODULE__{resume: literal}, tokens}
  end

  defp handle_literal(_tokens, {:error, _} = error) do
    error
  end

  defp skip_whitespace(<<char, rest::binary>>, tokens) when is_whitespace(char) do
    skip_whitespace(rest, tokens)
  end

  defp skip_whitespace(input, tokens) do
    do_lex(input, tokens)
  end
end
