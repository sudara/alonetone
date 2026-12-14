require "rails_helper"

RSpec.describe ListensController, type: :request do
  describe "GET /:login/history" do
    it "uses separate page keys for listened tracks and track plays" do
      user = users(:arthur)
      create_user_session(user)

      11.times do |i|
        Listen.create!(
          asset: assets(:valid_mp3),
          listener: user,
          track_owner: users(:sudara),
          created_at: i.minutes.ago
        )
        Listen.create!(
          asset: assets(:valid_arthur_mp3),
          listener: users(:sudara),
          track_owner: user,
          created_at: i.minutes.ago
        )
      end

      get listens_path(user.login)

      expect(response).to be_successful
      expect(response.body).to include("listens_page=2")
      expect(response.body).to include("track_plays_page=2")
    end

    it "shows the owner the plays of their tracks" do
      create_user_session(users(:arthur))
      Listen.create!(asset: assets(:valid_arthur_mp3), listener: users(:sudara), track_owner: users(:arthur))

      get listens_path(users(:arthur).login)

      expect(response.body).to include("Latest Listens to your tracks")
      expect(response.body).to include(assets(:valid_arthur_mp3).name)
    end

    it "does not query the track plays for a visitor, who can't see them" do
      queries = capture_queries { get listens_path(users(:sudara).login) }

      expect(response).to be_successful
      expect(response.body).not_to include("Latest Listens to your tracks")
      expect(queries.grep(/track_owner_id/)).to be_empty
    end

    it "pages the listening history in id order, which the listener_id index serves without a sort" do
      queries = capture_queries { get listens_path(users(:sudara).login) }

      history_page = queries.grep(/FROM `listens`.*`listener_id` = .*LIMIT/).first
      expect(history_page).to include("ORDER BY `listens`.`id` DESC")
    end

    it "shows the newest listens first" do
      user = users(:arthur)
      Listen.where(listener: user).delete_all
      Listen.create!(asset: assets(:valid_mp3), listener: user, track_owner: users(:sudara))
      Listen.create!(asset: assets(:valid_arthur_mp3), listener: user, track_owner: user)

      get listens_path(user.login)

      newest = response.body.index(assets(:valid_arthur_mp3).name)
      oldest = response.body.index(assets(:valid_mp3).name)
      expect(newest).to be < oldest
    end

    it "loads the tracks and their users for the whole page at once" do
      user = users(:arthur)
      [assets(:valid_mp3), assets(:valid_arthur_mp3), assets(:another_valid_asset_to_test_on_latest)].each do |asset|
        Listen.create!(asset: asset, listener: user, track_owner: asset.user)
      end

      queries = capture_queries { get listens_path(user.login) }

      expect(queries.grep(/FROM `assets` WHERE.*`assets`.`id` = /)).to be_empty
      expect(queries.grep(/FROM `profiles` WHERE.*`user_id` = /)).to be_empty
      expect(queries.grep(/FROM `settings` WHERE.*`user_id` = /)).to be_empty
    end

    it "leaves out a listen whose track is deleted" do
      user = users(:arthur)
      Listen.where(listener: user).delete_all
      deleted = assets(:valid_mp3)
      Listen.create!(asset: deleted, listener: user, track_owner: deleted.user)
      Listen.create!(asset: assets(:valid_arthur_mp3), listener: user, track_owner: user)
      deleted.soft_delete

      get listens_path(user.login)

      expect(response).to be_successful
      expect(response.body).to include(assets(:valid_arthur_mp3).name)
      expect(response.body).not_to include(deleted.name)
    end

    it "leaves out a play of the owner's track when that track is deleted" do
      user = users(:arthur)
      create_user_session(user)
      Listen.where(track_owner: user).delete_all
      deleted = assets(:valid_arthur_mp3)
      Listen.create!(asset: deleted, listener: users(:sudara), track_owner: user)
      deleted.soft_delete

      get listens_path(user.login)

      expect(response).to be_successful
      expect(response.body).to include("Latest Listens to your tracks")
      expect(response.body).not_to include(deleted.name)
    end
  end
end
