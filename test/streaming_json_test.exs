defmodule StreamingJSONTest do
  use ExUnit.Case

  test "parses JSON" do
    assert StreamingJSON.parse("{}") == :todo
  end
end
