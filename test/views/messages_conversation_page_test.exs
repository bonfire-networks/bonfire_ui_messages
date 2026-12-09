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

    test "is shown as a link to its origin while it waits to be cached, then from the stored file once it is" do
      # the sender is on another server, as an incoming message's is: made under the mocked HTTP adapter, which the setup swapped for the real one
      Application.put_env(:tesla, :adapter, Tesla.Mock)
      Tesla.Mock.mock_global(fn env -> ActivityPub.Test.HttpRequestMock.request(env) end)
      a = Bonfire.Social.Fake.fake_remote_user!()
      Application.put_env(:tesla, :adapter, {Tesla.Adapter.Finch, name: Bonfire.Finch})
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
      # the image the text places is a link to its origin once, and the page loads nothing from the origin
      |> assert_has("main a[href='#{origin}']", count: 1)
      |> refute_has("main [data-src='#{origin}']")
      |> refute_has("main [src='#{origin}']")

      # every other kind of file, attached to another message, is a link too: no player, no embed
      kinds =
        for {name, media_type, module} <- [
              {"v.mp4", "video/mp4", Bonfire.Files.VideoUploader},
              {"a.ogg", "audio/ogg", Bonfire.Files.DocumentUploader},
              {"d.pdf", "application/pdf", Bonfire.Files.DocumentUploader}
            ] do
          url = "http://127.0.0.1:#{port}/dm-#{name}"

          assert {:ok, kind_row} =
                   Bonfire.Files.save_url_as_media(
                     a,
                     url,
                     %{media_type: media_type, client_name: url},
                     module
                   )

          {url, kind_row}
        end

      {:ok, kinds_message} =
        Messages.send(
          a,
          %{
            post_content: %{html_body: "Other kinds qx85"},
            uploaded_media: Enum.map(kinds, &elem(&1, 1))
          },
          b
        )

      page =
        conn(user: b, account: b.account)
        |> visit("/discussion/#{kinds_message.id}")
        |> wait_async()
        |> assert_has("main", text: "Other kinds qx85")
        |> refute_has("main video")
        |> refute_has("main audio")
        |> refute_has("main iframe")

      for {url, _} <- kinds do
        page
        |> assert_has("main a[href='#{url}']")
        |> refute_has("main [src='#{url}']")
        |> refute_has("main [data-src='#{url}']")
      end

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

    test "a post's own page knows whether the post is public: a local-only one shows a link, a public one its image" do
      Application.put_env(:tesla, :adapter, Tesla.Mock)
      Tesla.Mock.mock_global(fn env -> ActivityPub.Test.HttpRequestMock.request(env) end)
      author = Bonfire.Social.Fake.fake_remote_user!()
      Application.put_env(:tesla, :adapter, {Tesla.Adapter.Finch, name: Bonfire.Finch})
      viewer = fake_user!(fake_account!())

      posted = fn boundary, name ->
        url = "https://remote.example/files/#{name}.png"

        assert {:ok, row} =
                 Bonfire.Files.save_url_as_media(
                   author,
                   url,
                   %{media_type: "image/png", client_name: url},
                   Bonfire.Files.ImageUploader
                 )

        assert {:ok, post} =
                 Bonfire.Posts.publish(
                   current_user: author,
                   post_attrs: %{
                     post_content: %{html_body: "A #{name} post qx86"},
                     uploaded_media: [row]
                   },
                   boundary: boundary
                 )

        {url, post}
      end

      {local_url, local_post} = posted.("local", "localonly")
      {public_url, public_post} = posted.("public", "everyone")

      conn(user: viewer, account: viewer.account)
      |> visit("/post/#{local_post.id}")
      |> wait_async()
      |> assert_has("main", text: "A localonly post qx86")
      |> assert_has("main a[href='#{local_url}']")
      |> refute_has("main [src='#{local_url}']")
      |> refute_has("main [data-src='#{local_url}']")

      conn(user: viewer, account: viewer.account)
      |> visit("/post/#{public_post.id}")
      |> wait_async()
      |> assert_has("main", text: "A everyone post qx86")
      |> assert_has("main [src='#{public_url}'], main [data-src='#{public_url}']")
      |> refute_has("main a[href='#{public_url}']")
    end
  end
end
