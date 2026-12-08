defmodule Bonfire.UI.Messages.MessagesConversationPageTest do
  @moduledoc """
  A message opens in its discussion page (the `/messages/:id` route is retired), which reads as a private conversation: titled "Conversation", without boost and like counts, and with an empty state that fits a conversation.
  """
  use Bonfire.UI.Messages.ConnCase, async: false
  use Bonfire.Common.Utils

  alias Bonfire.Messages

  @moduletag :ui

  test "a message's page reads as a conversation, not a public thread" do
    a = fake_user!(fake_account!())
    b = fake_user!(fake_account!())

    {:ok, message} = Messages.send(a, %{post_content: %{html_body: "Hello there qx82"}}, b)

    conn(user: b, account: b.account)
    |> visit("/discussion/#{message.id}")
    |> wait_async()
    |> assert_has("main", text: "Hello there qx82")
    |> assert_has("[data-role=page_title]", text: "Conversation")
    |> refute_has("[data-role=fediverse_reactions]")
    |> assert_has("[data-id=thread_empty]", text: "Reply below to continue the conversation.")
    |> refute_has("[data-id=thread_empty]", text: "Be the first to share your thoughts.")
  end

  test "a message opened from the conversation list previews as a conversation too" do
    a = fake_user!(fake_account!())
    b = fake_user!(fake_account!())

    {:ok, message} = Messages.send(a, %{post_content: %{html_body: "Hello again qx83"}}, b)

    modal_assigns =
      Bonfire.UI.Social.ActivityLive.thread_preview_modal_assigns(
        message.id,
        message.id,
        nil,
        nil,
        message,
        nil
      )

    assert modal_assigns[:conversation] == true
    assert modal_assigns[:activity_type] == "Conversation"
  end

  describe "a direct message attachment from another server" do
    @png File.read!(Bonfire.Files.Simulation.icon_file().path)

    setup do
      previous_adapter = Application.get_env(:tesla, :adapter)
      Application.put_env(:tesla, :adapter, {Tesla.Adapter.Finch, name: Bonfire.Finch})

      on_exit(fn ->
        if previous_adapter,
          do: Application.put_env(:tesla, :adapter, previous_adapter),
          else: Application.delete_env(:tesla, :adapter)
      end)

      :ok
    end

    test "is shown from its origin while it is a link, then from the stored file once it is cached" do
      a = fake_user!(fake_account!())
      b = fake_user!(fake_account!())
      on_exit(fn -> File.rm_rf!("data/uploads/#{a.id}") end)

      port =
        Bonfire.Common.HTTP.TestServer.start(fn conn ->
          conn
          |> Plug.Conn.put_resp_header("content-type", "image/png")
          |> Plug.Conn.resp(200, @png)
        end)

      Process.put(:ssrf_allow_hosts, ["127.0.0.1:#{port}"])
      origin = "http://127.0.0.1:#{port}/dm-attachment.png"

      # the row an incoming DM attachment is stored as, then attached by Messages.send as the ingest does
      assert {:ok, row} =
               Bonfire.Files.save_url_as_media(
                 a,
                 origin,
                 %{media_type: "image/png", client_name: origin},
                 Bonfire.Files.ImageUploader
               )

      {:ok, message} =
        Messages.send(
          a,
          %{
            post_content: %{
              html_body: ~s(<p>With a picture qx84<img src="#{origin}" alt=""/></p>)
            },
            uploaded_media: [row]
          },
          b
        )

      conn(user: b, account: b.account)
      |> visit("/discussion/#{message.id}")
      |> wait_async()
      |> assert_has("main", text: "With a picture qx84")
      # the image the text places shows once, from its origin: as the body's own `<img src>`, or through the lazy loader, which holds the URL in `data-src` and sets the `<img src>` in the browser
      |> assert_has("main [data-src='#{origin}'], main [src='#{origin}']", count: 1)

      assert {:ok, filled} = Bonfire.Files.cache_remote(row)
      stored_url = Bonfire.Common.Media.media_url(filled)
      refute stored_url == origin

      conn(user: b, account: b.account)
      |> visit("/discussion/#{message.id}")
      |> wait_async()
      # once: placed from the stored file, not also listed as an attachment, and the origin is requested nowhere
      |> assert_has("main [data-src='#{stored_url}'], main [src='#{stored_url}']", count: 1)
      |> refute_has("main [data-src='#{origin}']")
      |> refute_has("main [src='#{origin}']")
    end
  end
end
