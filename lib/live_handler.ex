defmodule Bonfire.UI.Groups.LiveHandler do
  use Bonfire.UI.Common.Web, :live_handler

  # a guest is sent to the remote interaction flow by the handler itself
  @guest_allowed_events ~w(join_group)

  alias Bonfire.Classify.Categories

  def handle_event("save_group_identity", %{"profile" => profile} = params, socket) do
    user = current_user_required!(socket)
    profile = Map.take(profile, ["name", "summary"])
    socket = assign(socket, :draft, profile)

    # the sensitive switch, which a mirror's settings don't show: left out then, so nothing changes it
    attrs =
      case params do
        %{"category" => %{"sensitive" => sensitive}} ->
          %{profile: profile, sensitive: sensitive == "true"}

        _ ->
          %{profile: profile}
      end

    # Uploads save independently, so the modal's opening snapshot can be stale.
    with {:ok, category} <-
           Categories.get(id(socket.assigns.category), [:default, current_user: user]),
         {:ok, category} <- Categories.update(user, category, attrs) do
      send_self(category: category)

      {:noreply,
       socket
       |> assign(category: category, draft: nil)
       |> Phoenix.LiveView.clear_flash()
       |> assign_flash(:info, l("Category updated!"))}
    else
      {:error, reason} ->
        error(reason, "Could not save group details")

        {:noreply,
         socket
         |> Phoenix.LiveView.clear_flash()
         |> assign_flash(:error, l("Could not save group details. Check the name and try again."))}
    end
  end

  # "Continue" on the notice of a group or topic marked sensitive: shows its feed and unblurs its header, in this socket only, so the next visit shows the notice again
  def handle_event("show_sensitive_group", _, socket),
    do: {:noreply, assign(socket, :sensitive_notice?, false)}

  # a pick in the address dropdown (the `Copy` hook copies it client-side): saved as the user's choice, and put in the socket's context at once, so the address shows in that form and the components re-render. A guest has nothing to save it to.
  def handle_event("set_address_form", %{"form" => form}, socket)
      when form in ["plain", "bang", "at"] do
    if user = current_user(socket) do
      case Bonfire.Common.Settings.put([:ui, :group_address_form], form, current_user: user) do
        {:ok, settings} -> {:noreply, maybe_assign_context(socket, settings)}
        _ -> {:noreply, socket}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("load_settings_people", _, socket),
    do: {:noreply, Bonfire.UI.Groups.Settings.PeopleLive.load_more(socket)}

  def handle_event("open_settings_people_search", _, socket),
    do: {:noreply, assign(socket, :search_open?, true)}

  # def handle_event("toggle_settings_people_add", _, socket),
  #   do: {:noreply, assign(socket, :add_open?, !socket.assigns[:add_open?])}

  def handle_event("search_settings_people", %{"members" => %{"search" => search}}, socket),
    do: {:noreply, Bonfire.UI.Groups.Settings.PeopleLive.search(socket, search)}

  def handle_event("clear_settings_people_search", _, socket),
    do: {:noreply, Bonfire.UI.Groups.Settings.PeopleLive.search(socket, "")}

  def handle_event("filter_members", %{"members" => %{"search" => search}}, socket),
    do: {:noreply, assign(socket, :member_search, search)}

  def handle_event("clear_member_search", _, socket),
    do: {:noreply, assign(socket, :member_search, "")}

  def handle_event("filter_member_role", %{"role" => role}, socket)
      when role in ["all", "moderators"],
      do: {:noreply, assign(socket, :member_role, role)}

  # from the members page: the list is the page's own, so it is taken off here
  def handle_event("remove_member", %{"id" => user_id}, socket) when is_binary(user_id) do
    case Categories.remove_member(
           current_user_required!(socket),
           e(assigns(socket), :category, nil),
           user_id
         ) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(
           feed: Enum.reject(e(assigns(socket), :feed, []) || [], &(id(&1) == user_id)),
           moderators: Enum.reject(e(assigns(socket), :moderators, []), &(id(&1) == user_id)),
           member_count: max((e(assigns(socket), :member_count, 1) || 1) - 1, 0)
         )
         |> assign_flash(:info, l("Removed from the group"))}

      error ->
        {:noreply, assign_flash(socket, :error, remove_member_error(error))}
    end
  end

  # from the members list in the group's settings, which keeps its own list
  def handle_event("remove_settings_member", %{"id" => user_id}, socket)
      when is_binary(user_id) do
    case Bonfire.UI.Groups.Settings.PeopleLive.remove(socket, user_id) do
      {:ok, socket} ->
        {:noreply, assign_flash(socket, :info, l("Removed from the group"))}

      {:error, error} ->
        {:noreply, assign_flash(socket, :error, remove_member_error(error))}
    end
  end

  # from the members page: its `moderators` are the page's own, so they are read again here
  def handle_event("make_moderator", %{"id" => user_id}, socket) when is_binary(user_id) do
    category = e(assigns(socket), :category, nil)

    case Categories.add_moderator(current_user_required!(socket), category, user_id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(moderators: Categories.moderators(category))
         |> assign_flash(:info, l("Moderator added"))}

      error ->
        error(error)
        {:noreply, assign_flash(socket, :error, l("Could not add moderator"))}
    end
  end

  def handle_event("remove_moderator", %{"id" => user_id}, socket) when is_binary(user_id) do
    category = e(assigns(socket), :category, nil)

    case Categories.remove_moderator(current_user_required!(socket), category, user_id) do
      {:ok, _} ->
        {:noreply,
         socket
         |> assign(moderators: Categories.moderators(category))
         |> assign_flash(:info, l("Moderator removed"))}

      error ->
        {:noreply, assign_flash(socket, :error, remove_moderator_error(error))}
    end
  end

  # from the members list in the group's settings, which keeps its own moderators
  def handle_event("make_settings_moderator", %{"id" => user_id}, socket)
      when is_binary(user_id) do
    case Bonfire.UI.Groups.Settings.PeopleLive.promote(socket, user_id) do
      {:ok, socket} ->
        {:noreply, assign_flash(socket, :info, l("Moderator added"))}

      {:error, _} ->
        {:noreply, assign_flash(socket, :error, l("Could not add moderator"))}
    end
  end

  def handle_event("remove_settings_moderator", %{"id" => user_id}, socket)
      when is_binary(user_id) do
    case Bonfire.UI.Groups.Settings.PeopleLive.demote(socket, user_id) do
      {:ok, socket} ->
        {:noreply, assign_flash(socket, :info, l("Moderator removed"))}

      {:error, error} ->
        {:noreply, assign_flash(socket, :error, remove_moderator_error(error))}
    end
  end

  def handle_event("join_group", %{"id" => id} = params, socket) do
    # the event can only carry an id, but this runs with the button's own socket, so use the group when the caller passed one (as the Follow handler does): a guest is sent to remote interaction with the group's canonical URL, and a bare id gives an object URL, which another server can't resolve to the group's actor
    object = assigned_object_or_id(socket, id)

    # replaced: a bare id made the guest's remote interaction URL point at `/pub/objects/<id>` rather than the group's actor
    # with {:ok, current_user} <- current_user_or_remote_interaction(socket, "join", id),
    with {:ok, current_user} <- current_user_or_remote_interaction(socket, "join", object),
         {:ok, result} <- Categories.join_and_follow_group(current_user, id) do
      after_membership_change(
        socket,
        id,
        e(params, "component", nil),
        # the context functions report only what they changed, so a key being absent means that half did not move
        my_membership:
          if(e(result, :requested, false), do: :requested, else: e(result, :member, false)),
        # joining a group also creates a follow, so flip the sibling Follow button live
        my_follow: if(e(result, :requested, false), do: :requested, else: true)
      )

      # joining also followed the group, so its topics are offered as after a Follow (not while the join is only requested)
      if !e(result, :requested, false),
        do:
          Bonfire.Classify.Web.GroupTopicsPickerLive.open(
            current_user,
            object,
            :follow,
            modal_id(socket)
          )

      {:noreply, socket}
    else
      {:error, :approval_required} ->
        {:noreply,
         assign_flash(
           socket,
           :error,
           l(
             "You still follow this group. Ask a group moderator to approve your membership before rejoining."
           )
         )}

      # a guest: `current_user_or_remote_interaction/3` hands back the socket already redirecting them to sign in or to remote interaction
      %Phoenix.LiveView.Socket{} = redirecting ->
        {:noreply, redirecting}

      # the same, for a visitor with no live socket, whose click is a plain request to the LiveHandler route (`bonfire_basic.js`): the conn comes back redirecting
      %Plug.Conn{} = redirecting ->
        {:noreply, redirecting}

      e ->
        error(e)
        {:noreply, assign_flash(socket, :error, l("Could not join group"))}
    end
  end

  def handle_event("leave_group", %{"id" => id} = params, socket) do
    with current_user <- current_user_required!(socket),
         {:ok, _} <- Categories.leave_group(current_user, id) do
      following? =
        maybe_apply(Bonfire.Social.Graph.Follows, :following?, [current_user, id],
          fallback_return: false
        )

      after_membership_change(socket, id, e(params, "component", nil),
        my_membership: false,
        my_follow: following?
      )

      Bonfire.UI.Common.OpenModalLive.close(modal_id(socket))

      {:noreply,
       assign_flash(
         socket,
         :info,
         if(following?,
           do: l("You left this group. You still follow its feed."),
           else: l("You left this group.")
         )
       )}
    else
      e ->
        error(e)
        Bonfire.UI.Common.OpenModalLive.close(modal_id(socket))
        {:noreply, assign_flash(socket, :error, l("Could not leave group"))}
    end
  end

  def handle_event("open_leave_confirm", %{"id" => id} = params, socket) do
    Bonfire.UI.Common.ReusableModalLive.set(
      [
        show: true,
        title_text: l("Leave group?"),
        no_actions: true,
        modal_assigns: [
          modal_component: Bonfire.Classify.Web.LeaveGroupConfirmLive,
          modal_component_stateful?: true,
          object_id: id,
          button_id: e(params, "component", nil),
          group_name: e(params, "group-name", l("this group")),
          join_mode: e(params, "join-mode", nil)
        ]
      ],
      modal_id(socket)
    )

    {:noreply, socket}
  end

  def handle_event("open_withdrawal", %{"id" => id} = params, socket) do
    Bonfire.UI.Common.ReusableModalLive.set(
      show: true,
      title_text: l("Withdraw join request?"),
      no_actions: true,
      modal_assigns: [
        modal_component: Bonfire.Classify.Web.WithdrawJoinRequestLive,
        modal_component_stateful?: true,
        object_id: id,
        button_id: e(params, "component", nil),
        group_name: e(params, "group-name", l("this group")),
        withdrawal_error: nil
      ]
    )

    {:noreply, socket}
  end

  def handle_event("close_dialog", _, socket) do
    Bonfire.UI.Common.OpenModalLive.close(modal_id(socket))
    {:noreply, socket}
  end

  def handle_event("cancel_join_request", %{"id" => id} = params, socket) do
    current_user = current_user_required!(socket)

    set_button = fn my_membership ->
      Bonfire.UI.Common.OpenModalLive.close()

      update_join_button(e(params, "component", nil), id, [my_membership: my_membership], nil)

      {:noreply, socket}
    end

    case Categories.cancel_join_request(current_user, id) do
      # any follow is deliberately left alone: withdrawing a request to JOIN a group is not unsubscribing from its feed, and the two are separate rows precisely so one can be undone without the other
      {:ok, _} ->
        set_button.(false)

      # already approved or declined elsewhere, so there is nothing to withdraw: show where the membership stands now
      {:error, :not_found} ->
        set_button.(Map.has_key?(Categories.member_of_groups?(current_user, [id]), id))

      error ->
        error(error)

        Phoenix.LiveView.send_update(Bonfire.Classify.Web.WithdrawJoinRequestLive,
          id: "modal_component",
          withdrawal_error: l("Could not withdraw your request. Please try again.")
        )

        {:noreply, socket}
    end
  end

  # Disabled: nothing sends this event any more, since every list of pending join requests decides them with `Bonfire.UI.Social.Activity.JoinRequestActionsLive` (event `Bonfire.Social.Requests:review`). Delete once that has settled.
  # def handle_event("accept_join_request", %{"id" => request_id}, socket) do
  #   with {:ok, _} <-
  #          Categories.accept_join_request(current_user_required!(socket), request_id) do
  #     {:noreply, assign_flash(socket, :info, l("Join request accepted"))}
  #   else
  #     e ->
  #       error(e)
  #       {:noreply, assign_flash(socket, :error, l("Could not accept join request"))}
  #   end
  # end

  def handle_event("new", %{} = attrs, socket) do
    Bonfire.Classify.LiveHandler.new(:group, attrs, socket)
  end

  def handle_event("autocomplete", %{"input" => _input}, _socket) do
    # TODO?
  end

  def handle_event("edit", _attrs, _socket) do
    # TODO?
  end

  # The event may not run in the Join button's socket (Leave runs in the dialog, the sidebar in PersistentLive), so tell the button and page explicitly. From PersistentLive the page is `parent_pid`.
  defp after_membership_change(socket, group_id, button_id, button_assigns) do
    context = e(assigns(socket), :__context__, %{})
    page_pid = if e(context, :sticky, nil), do: e(context, :parent_pid, nil)

    update_join_button(button_id, group_id, button_assigns, page_pid)

    send(page_pid || self(), {{Bonfire.Classify.LiveHandler, :refresh_membership}, group_id})

    # for a page holding the viewer's joined group ids (the /groups directory), which keeps them without asking again
    send(
      page_pid || self(),
      {{Bonfire.UI.Groups, :joined_groups_changed},
       {group_id, Keyword.get(button_assigns, :my_membership) == true}}
    )

    reload_sidebar(socket)
  end

  # the button that sent the event, by the id it sent; otherwise every Join button for the group on the page (`ComponentID`), looked up in the page's own process: from the sticky sidebar (`page_pid` set) the lookup is sent there, as the page's ids are only known in its process
  defp update_join_button(button_id, _group_id, assigns, page_pid) when is_binary(button_id),
    do:
      Bonfire.UI.Common.maybe_send_update(
        Bonfire.Classify.Web.JoinButtonLive,
        button_id,
        assigns,
        pid: page_pid
      )

  defp update_join_button(_button_id, group_id, assigns, page_pid) when is_pid(page_pid),
    do:
      send(
        page_pid,
        {{Bonfire.UI.Common.ComponentID, :send_updates},
         {Bonfire.Classify.Web.JoinButtonLive, group_id, assigns}}
      )

  defp update_join_button(_button_id, group_id, assigns, _page_pid),
    do:
      Bonfire.UI.Common.ComponentID.send_updates(
        Bonfire.Classify.Web.JoinButtonLive,
        group_id,
        assigns
      )

  @doc false
  def handle_info({:joined_groups_changed, {group_id, member?}}, socket) do
    socket = maybe_refresh_hero_page_header(socket, group_id, member?)
    Bonfire.UI.Groups.WidgetGroupUpdatesLive.joined_groups_changed()

    case assigns(socket)[:joined_group_ids] do
      %MapSet{} = joined ->
        {:noreply,
         assign(socket,
           joined_group_ids:
             if(member?, do: MapSet.put(joined, group_id), else: MapSet.delete(joined, group_id)),
           # the held outboxes of the joined groups are loaded again the next time their feed shows
           joined_outbox_ids: %{}
         )
         |> Bonfire.UI.Groups.ExploreLive.joined_groups_changed()}

      _ ->
        {:noreply, socket}
    end
  end

  @doc """
  A post was published in a group or topic the sidebar listens to (`Bonfire.Social.LivePush`'s `:new_activity`, broadcast on the outbox the group or topic boosts the post into, so its subject is that group or topic and its object the post). Only passes it on to the sidebar component, which holds the order and what it has already seen.
  """
  def handle_info({:new_activity, data}, socket) do
    activity = e(data, :activity, nil)

    post_id = e(activity, :object, :id, nil) || e(activity, :object_id, nil)
    subject_id = e(activity, :subject, :id, nil) || e(activity, :subject_id, nil)
    # the post's author, as the payload already holds it
    creator_id = e(activity, :object, :created, :creator_id, nil)

    if (user_id = current_user_id(socket)) && post_id && subject_id do
      Bonfire.UI.Common.ComponentID.send_updates(
        Bonfire.UI.Groups.SidebarGroupsLive,
        user_id,
        %{new_activity: %{post_id: post_id, subject_id: subject_id, creator_id: creator_id}}
      )
    end

    {:noreply, socket}
  end

  # joining or leaving swaps the hero, so whether it is compact and the page header follow
  defp maybe_refresh_hero_page_header(socket, group_id, member?) do
    group = e(assigns(socket), :frame_group, nil)

    if e(assigns(socket), :hero_shown?, false) and id(group) == group_id do
      compact? =
        Bonfire.UI.Groups.GroupHeroLive.compact?(member?, current_user: current_user(socket))

      socket
      |> assign(:hero_compact?, compact?)
      |> Bonfire.UI.Groups.GroupHeroLive.assign_page_header(
        group,
        compact?,
        if(e(assigns(socket), :type, nil) == :topic, do: e(assigns(socket), :category, nil))
      )
    else
      socket
    end
  end

  # the sidebar (PersistentLive) has its own modal
  defp modal_id(socket), do: Bonfire.UI.Common.ReusableModalLive.modal_id(assigns(socket))

  defp remove_member_error({:error, :last_moderator}),
    do: l("A group needs at least one moderator. Make someone else a moderator first.")

  defp remove_member_error({:error, :hosted_elsewhere}),
    do: l("This group is run on another instance, so its members are managed there.")

  defp remove_member_error(error) do
    error(error)
    l("Could not remove them from the group")
  end

  defp remove_moderator_error({:error, :last_moderator}),
    do: l("A group needs at least one moderator. Make someone else a moderator first.")

  defp remove_moderator_error(error) do
    error(error)
    l("Could not remove moderator")
  end

  # joining pins and leaving unpins
  defp reload_sidebar(socket) do
    if user_id = current_user_id(socket) do
      Bonfire.UI.Common.PersistentLive.maybe_send(socket, {:sidebar_groups, %{user_id: user_id}})
    end
  end
end
