defmodule CoopCache do
  use Application

  defmacro cached(name, key, do: block) do
    quote do
      name = unquote(name)
      key  = unquote(key)
      fun  = fn() ->
        unquote(block)
      end
      exec(name, key, false, fun)
    end
  end

  defmacro cached!(name, key, do: block) do
    quote do
      name = unquote(name)
      key  = unquote(key)
      fun  = fn() ->
        unquote(block)
      end
      exec(name, key, true, fun)
    end
  end

  def exec(name, key, bang, fun) do
      case :ets.lookup(name, key) do
        [] ->
          case GenServer.call(name, {:write_or_wait, key, fun}, :infinity) do
            {:ok, value}            -> {:ok, value}
            {:error, :cache_full}   -> Wormhole.capture(fun, [crush_report: true, timeout: :infinity]) |> strip_nocache
            {:error, error_message} -> {:error, error_message}
          end
          |> maybe_reraise(bang)
        [{_, value}] ->
          GenServer.cast(name, {:activity, key})
          {:ok, value}
      end

    end

  def strip_nocache({:ok, {:nocache, value}}) do
    {:ok, value}
  end
  def strip_nocache(reply) do
    reply
  end

  def maybe_reraise({:error, {exception, stack_trace}}, true) do
    reraise(exception, stack_trace)
  end
  def maybe_reraise(value, _), do: value

  def start(_type, _args) do
    {:ok, supervisor} = CoopCache.Supervisor.start_link()
    Application.get_env(:coop_cache, :caches)
    |> Enum.each(fn(spec) -> CoopCache.Supervisor.start_child(spec) end)
    {:ok, supervisor}
  end

  def start_child({name, options}) do
    {:ok, _} = DynamicSupervisor.start_child(:coop_cache_sup, %{id: :coop_cache_server, type: :worker, start: {CoopCache.Server, :start_link, [name, options]}})
  end
end
