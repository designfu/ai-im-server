-module(im_db).

-moduledoc """
Mnesia bootstrap and table management utilities for the IM backend.
""".

-export([setup/0, ensure_started/0, create_tables/0, reset/0]).

-include("im_records.hrl").

-doc "Starts Mnesia if needed and ensures all required tables exist.".
setup() ->
    ensure_started(),
    create_tables().

-doc "Starts Mnesia if it is not running.".
ensure_started() ->
    case mnesia:system_info(is_running) of
        yes -> ok;
        _ ->
            ok = mnesia:start()
    end.

-doc "Creates all tables (if missing) and waits for availability.".
create_tables() ->
    ok = ensure_table(id_counter, set, record_info(fields, id_counter), []),
    ok = ensure_table(user, set, record_info(fields, user), []),
    ok = ensure_table(contact_request, set, record_info(fields, contact_request), [from_handle, to_handle, pair_key]),
    ok = ensure_table(conversation, set, record_info(fields, conversation), [user_a_handle, user_b_handle]),
    ok = ensure_table(message, ordered_set, record_info(fields, message), [conversation_key]),
    ok = ensure_table(message_idempotency, set, record_info(fields, message_idempotency), []),
    ok = ensure_table(block_relation, set, record_info(fields, block_relation), [blocker_handle, blocked_handle]),
    ok = wait_for_tables([id_counter, user, contact_request, conversation, message, message_idempotency, block_relation]),
    ok.

-doc "Clears all application tables.".
reset() ->
    lists:foreach(
        fun(Tab) ->
            mnesia:clear_table(Tab)
        end,
        [id_counter, user, contact_request, conversation, message, message_idempotency, block_relation]
    ),
    ok.

ensure_table(Name, Type, Attributes, Indexes) ->
    case mnesia:create_table(Name, [
        {type, Type},
        {attributes, Attributes},
        {index, Indexes},
        {disc_copies, [node()]}
    ]) of
        {atomic, ok} -> ok;
        {aborted, {already_exists, Name}} -> ok;
        {aborted, {bad_type, Name, disc_copies, _Node}} ->
            ensure_table_ram_copy(Name, Type, Attributes, Indexes)
    end.

ensure_table_ram_copy(Name, Type, Attributes, Indexes) ->
    case mnesia:create_table(Name, [
        {type, Type},
        {attributes, Attributes},
        {index, Indexes},
        {ram_copies, [node()]}
    ]) of
        {atomic, ok} -> ok;
        {aborted, {already_exists, Name}} -> ok;
        {aborted, _Reason} -> ok
    end.

wait_for_tables(Tables) ->
    case mnesia:wait_for_tables(Tables, 10000) of
        ok -> ok;
        {timeout, Missing} -> erlang:error({mnesia_tables_timeout, Missing});
        {error, Reason} -> erlang:error({mnesia_tables_error, Reason})
    end.
