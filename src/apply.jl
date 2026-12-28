# Applying commands to a session: validate, record what reverts them, perform, and update
# the brew, refusing (and reverting) the edits after which the quiver no longer brews.

"""
    apply!(s::Session, cmd::EditCommand)

Applies the edit `cmd` to the session `s`:

1. validates it ([`validate`](@ref)); BrewQuiver checks the rules of the quiver as it is
   performed, before changing anything;
2. records what reverts it ([`revert_record`](@ref));
3. performs it, and updates the brew with `rebrew!` from the nodes it [`affected`](@ref)
   (falling back to `brew`), unless it only changes the layout ([`LayoutOnly`](@ref));
4. updates the selection (following a renamed node, dropping removed items).

A refused command throws a [`CommandError`](@ref) and leaves the session as it was. That
includes an edit after which a quiver that brewed no longer does (e.g. a drain with not
enough liquid): the edit is reverted. A quiver that did not brew (loaded so) can be edited
until it does.

Returns what the command gives: the `Solution` of a [`Solve`](@ref), else `nothing`.
"""
apply!(s::Session, cmd::EditCommand) = last(_apply!(s, cmd))

function _apply!(s::Session, cmd::EditCommand)
    before = copy(s.selection)
    step, value, rec = _do!(s, cmd)
    try
        _update_brew!(s, brew_effect(cmd), step.affected, rec, cmd)
    catch
        s.selection = before
        rethrow()
    end
    step = _with_after(step, s)
    _record!(s, step, before)
    return step, value
end

# whether an error caught refuses what was asked (an argument not valid), rather than being
# a bug to rethrow; and the `CommandError` of a refused command (the WebAssembly build can't
# tell errors apart: it takes them all as refusals)
_refused(e) = e isa Union{CommandError, ArgumentError, DomainError}
_command_error(cmd, e::CommandError) = e
_command_error(cmd, e) = CommandError(describe(cmd), _failure(e))

# perform a command, refusing it (a `CommandError`) if it is not valid (replaced in the
# WebAssembly build, which can't read the error)
function _try_perform!(s::Session, cmd::EditCommand, rec)
    try
        return perform!(s, cmd)
    catch e
        # (BrewQuiver checks before changing anything; a snapshot is restored anyway)
        rec isa Snapshot && _revert!(s, rec)
        _refused(e) || rethrow()
        throw(_command_error(cmd, e))
    end
end

# validate, record and perform a command, and update the selection (not the brew); the step,
# the value of the command, and what reverts it
function _do!(s::Session, cmd::EditCommand)
    validate(cmd, s.quiver)
    rec = _record_before(s, cmd)
    aff = affected(cmd, s.quiver)
    value = _try_perform!(s, cmd, rec)
    _update_selection!(s, cmd)
    _prune_selection!(s)
    step = Applied(cmd, rec, aff, describe(cmd), _keytext(mergekey(cmd)), brew_effect(cmd) isa LayoutOnly, nothing)
    return step, value, rec
end

# the merge key of a command as text, to compare (its parts: symbols, numbers, strings)
_keytext(::Nothing) = nothing
_keytext(k::Tuple) = join(map(string, k), "\0")

# what reverts a command applied to `s` (the WebAssembly build keeps a copy of the quiver:
# its commands can't be dispatched on later), and the step with the quiver after it (kept
# only by the WebAssembly build, for redo)
_record_before(s::Session, cmd::EditCommand) = _revert_record(s, cmd)
_with_after(step::Applied, s::Session) = step

# what reverts `cmd` in the session: its record on the quiver, or more for the commands that
# change the session itself
_revert_record(s::Session, cmd::EditCommand) = revert_record(cmd, s.quiver)

function _update_brew!(s::Session, ::Rebrews, aff, rec, cmd)
    brewed = isbrewed(s)
    e = _rebrew!(s, aff)
    e === nothing && return s
    if brewed
        _revert!(s, rec)
        throw(CommandError(describe(cmd), "the quiver would no longer brew: " * e))
    end
    s.status = BrewFailed(e)
    return s
end
_update_brew!(s::Session, ::LayoutOnly, aff, rec, cmd) = (empty!(s.changed); s)

# undo the change of the quiver recorded by `rec` (not the brew)
_revert!(s::Session, rec::Inverse) = (perform!(s, rec.command); s)
_revert!(s::Session, rec::Snapshot) = (s.quiver = deepcopy(rec.quiver); s)
_revert!(s::Session, rec::QuiverCopy) = (s.quiver = _copy_quiver(rec.quiver); s.models = rec.models; s)

# the selection follows renamed nodes, and the arrows after a removed one
_update_selection!(s::Session, ::EditCommand) = s
function _update_selection!(s::Session, c::RenameNode)
    f(l) = l == c.old ? c.new : l
    s.selection = unique!(ItemRef[_rename_ref(r, f) for r in s.selection])
    return s
end
_rename_ref(r::NodeRef, f) = NodeRef(f(r.label))
_rename_ref(r::ArrowRef, f) = ArrowRef(f(r.source), f(r.destination), r.index)
function _update_selection!(s::Session, c::RemoveArrow)
    same(r) = r isa ArrowRef && r.source == c.source && r.destination == c.destination
    s.selection = ItemRef[same(r) && r.index > c.index ? ArrowRef(r.source, r.destination, r.index - 1) : r
                          for r in s.selection
                          if !(same(r) && r.index == c.index)]
    return s
end
