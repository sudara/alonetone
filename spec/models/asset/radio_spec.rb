require "rails_helper"

RSpec.describe Asset::Radio, type: :model do
  describe ".radio" do
    %w[latest popular most_favorited favorites].each do |channel|
      it "preloads what a track row reads from the user on #{channel}" do
        assets = Asset.radio(channel, nil).limit(2).to_a
        expect(assets).not_to be_empty

        assets.each do |asset|
          expect(asset.association(:user)).to be_loaded
          %i[profile settings avatar_image_attachment].each do |name|
            expect(asset.user.association(name)).to be_loaded
          end
        end
      end
    end

    it "preloads the avatar blob" do
      asset = Asset.radio('latest', nil).where(user: users(:henri_willig)).first

      expect(asset.user.avatar_image_attachment.association(:blob)).to be_loaded
    end
  end

  describe ".radio_depth" do
    it "stops the count at the depth limit" do
      stub_const('Asset::Radio::MAX_DEPTH', 2)

      expect(Asset.radio_depth(Asset.radio('latest', nil))).to eq(2)
    end

    it "keeps a lower limit that the channel sets" do
      expect(Asset.radio_depth(Asset.radio('latest', nil).limit(1))).to eq(1)
    end
  end
end
