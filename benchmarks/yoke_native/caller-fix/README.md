# Experimental Yoke 0.40.0 integration

[Four focused tasks](focused.md) · [Three broader tasks](#three-broader-tasks)

Start with the [adapter](../adapter.ex) and [Yoke patch](../yoke-0400.patch). The adapter resolves selected targets before Yoke checks permissions. This trial uses the single-service adapter. The [project source](../../../lib) contains the Elixir library and standalone proxy including fragment matching, weighted sampling and optional service filtering. The Yoke trial does not exercise that multi-service interface.

Both arms used the same [Ragex 0.50.1 patch](ragex-0.50.1-callers.patch). It resolves literal aliases and adds distinct call-site lines while preserving definition lines. Reindex after applying. See the [focused tests](tests.exs). This is review material, not an installer or a full upstream test run.

## Three broader tasks

DeepSeek V4.1 Flash via OpenCode Go, 183 lib files from Yoke v0.40.0, fresh indexes, unchanged author prompt. Three paired tasks in [tasks.json](tasks.json). Direct exposed 134 tools and the trial 25. Input fell by 22,128 tokens on each first request. Across 12 requests per arm, total tokens were 356,461 direct and 91,208 deferred, including 261,632 and 63,232 cached. Reported allowances 0.00945942 and 0.00306609 respectively.

Both omitted the failed manager itself from the restart list (see restart.exs). Direct traced removal successfully, deferred reached five requests without a final answer. Both explained the shutdown path. No graph invocations in either arm. Grepex never searched its catalogue. Direct called the Ragex grep alias once. These results measure context savings and do not establish equivalent quality or reliable graph use.

Shutdown caveat: both answers covered the requested call and catch but blurred the two groups. Waiting callers get {:error, :shutting_down} at line 363. Shutdown callers get :ok once activations drain at line 471.
