require "rails_helper"

RSpec.describe Playlist, type: :model do
  it 'should be valid with title, description, user' do
    expect(playlists(:owp)).to be_valid
  end

  it 'should use its permalink as param' do
    expect(playlists(:owp).permalink).to eq(playlists(:owp).to_param)
  end

  it 'should know if it has tracks' do
    expect(playlists(:mix).has_tracks?).to eq(true)
  end

  it 'should know if it is empty (does not have tracks)' do
    expect(playlists(:empty).empty?).to eq(true)
  end

  it "should know playlist is an album" do
    expect(playlists(:owp).is_mix?).to eq(false)
  end

  it 'should be valid' do
    expect(playlists(:owp)).to be_valid
  end

  it "should update a-ok" do
    playlist = playlists(:mix)
    expect(playlist.save).to eq(true)
  end

  it 'should know if it is a mix on update' do
    playlist = playlists(:mix)
    expect(playlist.is_mix?).to eq(true)
  end

  it 'should always belong to a user' do
    expect(playlists(:mix).user).not_to be_nil
  end

  it "should deliver its tracks in order of the position" do
    expect(playlists(:owp).tracks.first.position).to eq(1)
    expect(playlists(:owp).tracks[1].position).to eq(2)
  end

  describe "#embeddable?" do
    let(:playlist) { playlists(:will_studd_rockfort) }

    before { playlist.user.update_column(:moderator, true) }

    it "is true for a public playlist of a moderator" do
      expect(playlist).to be_embeddable
    end

    it "is false when the user is not a moderator" do
      playlist.user.update_column(:moderator, false)
      expect(playlist).not_to be_embeddable
    end

    it "is false for a private playlist" do
      playlist.published = false
      expect(playlist).not_to be_embeddable
    end

    it "is false for a favorites playlist" do
      playlist.is_favorite = true
      expect(playlist).not_to be_embeddable
    end

    it "is false when no track can be embedded" do
      playlist.assets.update_all(private: true)
      expect(playlist.reload).not_to be_embeddable
    end

    it "only counts published tracks by artists who can embed" do
      private_asset = assets(:will_studd_rockfort_combalou)
      private_asset.update_column(:private, true)
      guest_asset = assets(:henri_willig_the_goat)
      playlist.tracks.create!(asset: guest_asset, user: playlist.user)

      embeddable = playlist.reload.embeddable_tracks.map(&:asset)
      expect(embeddable).not_to include(private_asset, guest_asset)
      expect(embeddable.size).to eq(2)
    end
  end

  describe "publishable" do
    let(:playlist) do
      Playlist.new(
        is_favorite: false,
        published: false,
        tracks_count: 2
      )
    end

    it "can be published" do
      expect(playlist).to be_publishable
    end

    it "is not public when has no tracks" do
      playlist.tracks_count = 0
      expect(playlist).to_not be_publishable
    end
  end

  describe "publishing" do
    it "shouldn't allow publish unless playlist has 2 tracks" do
      playlist = playlists(:henri_willig_unpublished)
      playlist.tracks.first.destroy
      playlist.reload # tracks_count needs to be reloaded
      expect(playlist.tracks_count).to eql(1)
      playlist.published = true
      playlist.save
      expect(playlist.published_at).to be_nil
      expect(playlist.published?).to be_falsey
    end

    it "should set published_at" do
      playlist = playlists(:henri_willig_unpublished)
      playlist.published = true
      expect(playlist.publishing?).to be_truthy
      playlist.save
      playlist.reload
      expect(playlist.published_at).to be_present
      expect(playlist.published?).to be_truthy
    end

    it "shouldn't update published_at when unpublishing and publishing again" do
      playlist = playlists(:henri_willig_unpublished)
      playlist.published = true
      playlist.save
      expect(playlist.published_at).to be_present
      first_published_at = playlist.published_at
      playlist.published = false
      playlist.save
      playlist.published = true
      playlist.save
      playlist.reload
      expect(playlist.published_at).to eql(first_published_at)
    end
  end

  describe "scopes" do
    it "select playlists which shall be shown on the homepage" do
      playlists = Playlist.for_home.to_a
      # NOTE: this number may change as fixture are added.
      expect(playlists.size).to eq(2)

      last_time = Time.zone.now
      playlists.each do |playlist|
        expect(playlist.created_at).to be < last_time
        expect(playlist).to be_published

        last_time = playlist.created_at
      end
    end

    it 'include user avatars and cover image to prevent n+1 queries' do
      expect do
        Playlist.with_preloads.each do |playlist|
          playlist.cover_image
          playlist.user.avatar_image
        end
      end.to perform_queries(count: 6)
    end
  end

  context "favorites" do
    it 'should create a new playlist for a user who does not have one' do
      expect(users(:sandbags).playlists.favorites).not_to be_present
      users(:sandbags).toggle_favorite(assets(:valid_mp3))
      expect(users(:sandbags).playlists.favorites.first).to be_present
    end

    it "should set a permalink for playlist" do
      users(:sandbags).toggle_favorite(assets(:valid_mp3))
      expect(users(:sandbags).playlists.favorites.first.permalink).not_to be_nil
    end

    it "should set is_mix true" do
      users(:sandbags).toggle_favorite(assets(:valid_mp3))
      expect(users(:sandbags).playlists.favorites.first.is_mix).to eq(true)
    end
  end

  describe 'cover quality' do
    it 'defaults to modern' do
      playlist = Playlist.new
      expect(playlist.cover_quality).to eq('modern')
      expect(playlist.modern_cover_quality?).to eq(true)
    end

    it 'can be ancient' do
      playlist = playlists(:henri_willig_polderkaas)
      playlist.update(cover_quality: :ancient)
      expect(playlist.cover_quality).to eq('ancient')
    end

    it 'can be legacy' do
      playlist = playlists(:henri_willig_polderkaas)
      playlist.update(cover_quality: :legacy)
      expect(playlist.cover_quality).to eq('legacy')
    end
  end

  describe "assigning a new cover image" do
    context "without a cover" do
      let(:playlist) { playlists(:william_shatners_favorites) }

      it "creates the cover" do
        playlist.update!(cover_image: file_fixture_uploaded_file('blue_de_bresse.jpg'))
        expect(playlist.cover_image).to be_attached
      end
    end

    context "with an cover" do
      let(:playlist) { playlists(:will_studd_rockfort) }

      it "replaces the cover" do
        playlist.update!(cover_image: file_fixture_uploaded_file('blue_de_bresse.jpg'))
        expect(playlist.cover_image).to be_attached
      end
    end
  end

  describe "cover validation" do
    it "can be a jpg" do
      jpg_cover = Playlist.new(user: users(:will_studd), title: "jpg jump",
        cover_image: file_fixture_uploaded_file(
          'jeffdoessudara.jpg', filename: 'jeffdoessudara.jpg', content_type: 'image/jpeg'
        ))
      expect(jpg_cover).to be_valid
    end

    it "can a png file" do
      png_cover = Playlist.new(user: users(:will_studd), title: "jpg jump",
        cover_image: file_fixture_uploaded_file(
          'alonetone.png', filename: 'alonetone.png', content_type: 'image/png'
        ))
      expect(png_cover).to be_valid
    end

    it "cannot be a webp file" do
      webp_cover = Playlist.new(user: users(:will_studd), title: "jpg jump",
        cover_image: file_fixture_uploaded_file(
          'alonetone.webp', filename: 'alonetone.webp', content_type: 'image/webp'
        ))
      expect(webp_cover).not_to be_valid
      expect(webp_cover.errors[:cover_image]).to_not be_empty
    end
  end

  describe "generating URLs to their cover" do
    context "with a cover" do
      let(:playlist) { playlists(:will_studd_rockfort) }

      it "knows the playlist has an cover" do
        expect(playlist.cover_image_present?).to eq(true)
      end

      it "returns a location to a variant" do
        location = playlist.cover_image_location(variant: :large_avatar)
        expect(location).to_not be_signed
        expect(location).to be_kind_of(Storage::Location)
        expect(location.attachment).to be_kind_of(ActiveStorage::VariantWithRecord)
      end
    end

    context "without an cover" do
      let(:playlist) { playlists(:william_shatners_favorites) }

      it "knows the playlist does not have an cover" do
        expect(playlist.cover_image_present?).to eq(false)
      end

      it "does not return a URL to a variant" do
        expect(playlist.cover_image_location(variant: :large_avatar)).to be_nil
      end
    end
  end

  describe "soft deletion" do
    it "only soft deletes" do
      expect do
        Playlist.all.map(&:soft_delete)
      end.not_to change { Playlist.unscoped.count }
    end

    it "changes scope" do
      original_count = Playlist.count
      expect do
        Playlist.all.map(&:soft_delete)
      end.to change { Playlist.count }.from(original_count).to(0)
    end
  end

  describe 'slug' do
    let(:title) { 'Music for the Masses' }
    let(:slug) { Slug.generate(title) }

    it 'updates when the name changes' do
      playlist = Playlist.new(title: title)
      expect(playlist.permalink).to eq(slug)
    end

    it 'saves the permalink after creation' do
      playlist = Playlist.create!(user: users(:henri_willig), title: title)
      expect(playlist.reload.permalink).to eq(slug)
    end

    it 'updates after title update' do
      playlist = playlists(:jamie_kiesl_loves)
      playlist.update(title: title)
      expect(playlist.reload.permalink).to eq(slug)
    end

    it 'increments the slug in case of a collision' do
      existing = playlists(:jamie_kiesl_loves)
      playlist = Playlist.create!(user: users(:jamie_kiesl), title: existing.title)
      expect(playlist.reload.permalink).to eq('jamie-loves-2')
    end
  end
end
