require 'rails_helper'

RSpec.describe CommentsController, type: :request do
  before do
    akismet_stub_response_ham
  end

  context "spamming" do
    let!(:asset) { assets(:valid_mp3) }

    it "should mark as spam if body contains multiple banned words" do
      akismet_stub_submit_ham
      akismet_stub_submit_spam
      params = { :comment => { "body" => "https sex", "private" => "0", "commentable_type" => "Asset", "commentable_id" => asset.id }, "user_id" => users(:sudara).login, "track_id" => assets(:valid_mp3).permalink }
      expect do
        post(
          "/comments",
          params: params,
          headers: {
            'x-forwarded-for' => '8.8.8.8',
            'user-agent' => 'webkit'
          }
        )
      end.to change(Comment.with_deleted, :count)
      expect(Comment.with_deleted.last.is_spam).to be true
    end

    it "should allow one banned word" do
      akismet_stub_response_ham
      akismet_stub_submit_spam
      params = { :comment => { "body" => "https", "private" => "0", "commentable_type" => "Asset", "commentable_id" => asset.id }, "user_id" => users(:sudara).login, "track_id" => assets(:valid_mp3).permalink }
      expect do
        post(
          "/comments",
          params: params,
          headers: {
            'x-forwarded-for' => '8.8.8.8',
            'user-agent' => 'webkit'
          }
        )
      end.to change(Comment, :count)
      expect(Comment.last.is_spam).to be false
    end
  end

  it "saves a comment from a visitor with a very long referrer and user agent" do
    params = { comment: { body: "lovely", private: "0", commentable_type: "Asset", commentable_id: assets(:valid_mp3).id } }
    referrer = "https://alonetone.com/sudara/tracks/song?fbclid=#{'x' * 300}"
    user_agent = "webkit #{'x' * 300}"
    expect do
      post "/comments", params: params, headers: { 'referer' => referrer, 'user-agent' => user_agent }
    end.to change(Comment, :count).by(1)
    expect(response).to have_http_status(201)
    expect(Comment.last).to have_attributes(referrer: referrer.first(255), user_agent: user_agent.first(255))
  end

  context "when Akismet flags a comment" do
    let!(:asset) { assets(:valid_mp3) }

    it "still saves it but marks is_spam (so it's hidden from public views)" do
      akismet_stub_response_spam
      akismet_stub_submit_spam
      params = { comment: { body: "anything", private: "0", commentable_type: "Asset", commentable_id: asset.id } }
      expect do
        post "/comments", params: params, headers: { 'x-forwarded-for' => '8.8.8.8', 'user-agent' => 'webkit' }
      end.to change(Comment.with_deleted, :count).by(1)
      expect(response).to have_http_status(201)
      expect(Comment.with_deleted.last.is_spam).to be true
      expect(Comment.with_deleted.last.soft_deleted?).to be true
    end
  end

  context "when Rakismet is not configured (no key, e.g. dev with key commented out)" do
    let!(:asset) { assets(:valid_mp3) }

    before { allow(Rakismet).to receive(:key).and_return(nil) }

    it "saves the comment as ham without calling Akismet" do
      params = { comment: { body: "hi", private: "0", commentable_type: "Asset", commentable_id: asset.id } }
      expect do
        post "/comments", params: params, headers: { 'x-forwarded-for' => '8.8.8.8', 'user-agent' => 'webkit' }
      end.to change(Comment, :count).by(1)
      expect(response).to have_http_status(201)
      expect(Comment.last.is_spam).to be false
      expect(a_request(:post, /akismet/i)).not_to have_been_made
    end
  end

  context "guest rate limiting" do
    let!(:asset) { assets(:valid_mp3) }

    it "should allow a guest to comment" do
      params = { :comment => { "body" => "Comment", "private" => "0", "commentable_type" => "Asset", "commentable_id" => asset.id }, "user_id" => users(:sudara).login, "track_id" => assets(:valid_mp3).permalink }
      expect do
        post(
          "/comments",
          params: params,
          headers: {
            'x-forwarded-for' => '8.8.8.8',
            'user-agent' => 'webkit'
          }
        )
      end.to change(Comment, :count)
      expect(response).to have_http_status(201)
    end

    it "should not allow a guest to comment more than 5 times in 24 hours" do
      params = { :comment => { "body" => "Rate Limited Yall", "private" => "0", "commentable_type" => "Asset", "commentable_id" => asset.id }, "track_id" => assets(:valid_mp3).permalink }
      5.times do |i|
        params[:comment][:body] = "Comment rate limit num #{i}"
        expect do
          post(
            "/comments",
            params: params,
            headers: {
              'x-forwarded-for' => '8.8.8.8',
              'user-agent' => 'webkit'
            }
          )
        end.to change(Comment, :count)
        expect(Comment.last.remote_ip).to eql('8.8.8.8')
        expect(response).to have_http_status(201)
      end
      expect do
        params[:comment][:body] = "Comment rate limit num 6"
        post(
          "/comments",
          params: params,
          headers: {
            'x-forwarded-for' => '8.8.8.8',
            'user-agent' => 'webkit'
          }
        )
      end.not_to change(Comment, :count)
      expect(response).not_to be_successful
    end

    it "rejects a comment from a banned IP range without asking Akismet" do
      BannedIp.create!(ip: '8.8.0.0/16')
      BannedIp.clear_cache
      params = { :comment => { "body" => "Comment", "private" => "0", "commentable_type" => "Asset", "commentable_id" => asset.id }, "track_id" => asset.permalink }
      expect_any_instance_of(Comment).not_to receive(:spam?)
      expect do
        post "/comments", params: params, headers: { 'x-forwarded-for' => '8.8.4.4', 'user-agent' => 'webkit' }
      end.not_to change { Comment.with_deleted.count }
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "rejects a comment with a commentable_type other than Asset" do
      params = { :comment => { "body" => "Comment", "private" => "0", "commentable_type" => "Asset').(abcd", "commentable_id" => asset.id }, "track_id" => asset.permalink }
      expect do
        post "/comments", params: params, headers: { 'x-forwarded-for' => '8.8.8.8', 'user-agent' => 'webkit' }
      end.not_to change { Comment.with_deleted.count }
      expect(response).to have_http_status(:unprocessable_content)
    end

    context "with forgery protection on" do
      before { ActionController::Base.allow_forgery_protection = true }
      after { ActionController::Base.allow_forgery_protection = false }

      let(:params) { { :comment => { "body" => "Comment", "private" => "0", "commentable_type" => "Asset", "commentable_id" => asset.id }, "track_id" => asset.permalink } }

      it "rejects a guest comment without a valid CSRF token" do
        expect do
          post "/comments", params: params, headers: { 'x-forwarded-for' => '8.8.8.8', 'user-agent' => 'webkit' }
        end.not_to change { Comment.with_deleted.count }
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "accepts a guest comment with a valid CSRF token" do
        get user_track_path(users(:sudara), asset)
        token = Nokogiri::HTML(response.body).at_css('meta[name="csrf-token"]')['content']
        expect do
          post "/comments", params: params, headers: { 'x-forwarded-for' => '8.8.8.8', 'user-agent' => 'webkit', 'X-CSRF-Token' => token }
        end.to change(Comment, :count).by(1)
        expect(response).to have_http_status(201)
      end
    end

    context "with forgery protection on and a logged-in user" do
      before do
        create_user_session(users(:arthur))
        ActionController::Base.allow_forgery_protection = true
      end

      after { ActionController::Base.allow_forgery_protection = false }

      let(:params) { { :comment => { "body" => "Comment", "private" => "0", "commentable_type" => "Asset", "commentable_id" => asset.id }, "track_id" => asset.permalink } }

      it "rejects a comment without a valid CSRF token instead of posting it as a guest" do
        expect do
          post "/comments", params: params, headers: { 'user-agent' => 'webkit' }
        end.not_to change { Comment.with_deleted.count }
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "accepts a comment with a valid CSRF token and credits the user" do
        get user_track_path(users(:sudara), asset)
        token = Nokogiri::HTML(response.body).at_css('meta[name="csrf-token"]')['content']
        expect do
          post "/comments", params: params, headers: { 'user-agent' => 'webkit', 'X-CSRF-Token' => token }
        end.to change(Comment, :count).by(1)
        expect(Comment.last.commenter).to eq(users(:arthur))
      end
    end
  end

  context "basics" do
    let(:asset) { assets(:valid_mp3) }
    let(:params) do
      {
        comment: {
          body: "Comment",
          private: "0",
          commentable_type: "Asset",
          commentable_id: asset.id
        },
        user_id: users(:sudara).login,
        track_id: asset.permalink
      }
    end

    it "allows anyone to view the comments index" do
      get "/comments"

      expect(response).to be_successful
      expect(response.body).to include("Recent Comments")
    end

    it "renders a user's comments index when a commented-on track was soft-deleted" do
      assets(:valid_mp3).soft_delete

      get user_comments_path('sudara')

      expect(response).to be_successful
    end

    it "renders the index with comment controls when an authorized viewer's commented-on track was soft-deleted" do
      create_user_session(users(:sudara))
      assets(:valid_mp3).soft_delete

      get user_comments_path('sudara')

      expect(response).to be_successful
    end

    it "loads the commenters and track owners of a user's comments page at once" do
      commenters = [users(:henri_willig), users(:william_shatner), users(:jamie_kiesl)]
      commenters.each do |commenter|
        Comment.create!(commentable: assets(:valid_arthur_mp3), commenter: commenter, body: "nice from #{commenter.login}")
      end
      commented_on = [assets(:valid_mp3), assets(:another_valid_asset_to_test_on_latest)]
      commented_on.each do |asset|
        Comment.create!(commentable: asset, commenter: users(:arthur), body: "arthur on #{asset.permalink}")
      end
      track_owner_ids = commented_on.map(&:user_id)
      one_by_one = lambda do |queries, table|
        queries.filter_map { |sql| sql[/FROM `#{table}` WHERE `#{table}`.`user_id` = (\d+)/, 1]&.to_i }
      end

      queries = capture_queries { get user_comments_path('arthur') }

      expect(response).to be_successful
      expect(one_by_one.call(queries, 'profiles')).not_to include(*commenters.map(&:id), *track_owner_ids)
      expect(one_by_one.call(queries, 'settings')).not_to include(*track_owner_ids)
    end

    it "allows a guest to comment on a track" do
      expect do
        post "/comments", params: params, headers: { 'X-Requested-With' => 'XMLHttpRequest' }
      end.to change { Comment.count }.by(1)
      expect(response).to be_successful
    end

    it "allows a user to comment on a track" do
      create_user_session(users(:arthur))

      post "/comments", params: params, headers: { 'X-Requested-With' => 'XMLHttpRequest' }

      expect(response).to be_successful
    end

    it "allows a private comment on a track" do
      create_user_session(users(:arthur))

      post "/comments",
        params: params.deep_merge(comment: { private: "1" }),
        headers: { 'X-Requested-With' => 'XMLHttpRequest' }

      expect(response).to be_successful
      expect(Comment.last).to be_private
    end
  end

  context "spam handling" do
    it "sends email to track owner if comment was not spam" do
      create_user_session(users(:sudara))
      params = {
        comment: {
          body: "Comment yo!",
          commentable_type: "Asset",
          commentable_id: assets(:valid_arthur_mp3).id
        },
        user_id: users(:sudara).login,
        track_id: assets(:valid_mp3).permalink
      }

      expect do
        post "/comments", params: params, headers: { 'X-Requested-With' => 'XMLHttpRequest' }
      end.to change { ActionMailer::Base.deliveries.size }.by(1)
    end

    it "does not email track owner if comment is spam" do
      create_user_session(users(:arthur))
      akismet_stub_response_spam
      params = {
        comment: {
          body: "viagra-test-123",
          private: "1",
          commentable_type: "Asset",
          commentable_id: assets(:valid_arthur_mp3).id
        },
        user_id: users(:sudara).login,
        track_id: assets(:valid_mp3).permalink
      }

      expect do
        post "/comments", params: params, headers: { 'X-Requested-With' => 'XMLHttpRequest' }
      end.not_to change { ActionMailer::Base.deliveries.size }
    end

    it "increments comment_count if comment was not spam" do
      asset = assets(:valid_mp3)
      params = {
        comment: {
          body: "Comment",
          private: "0",
          commentable_type: "Asset",
          commentable_id: asset.id
        },
        user_id: users(:sudara).login,
        track_id: asset.permalink
      }

      expect do
        post "/comments", params: params, headers: { 'X-Requested-With' => 'XMLHttpRequest' }
      end.to change { asset.reload.comments_count }.by(1)
    end

    it "does not increment comment_count if comment is spam" do
      asset = assets(:valid_arthur_mp3)
      akismet_stub_response_spam
      params = {
        comment: {
          body: "viagra-test-123",
          private: "1",
          commentable_type: "Asset",
          commentable_id: asset.id
        },
        user_id: users(:sudara).login,
        track_id: assets(:valid_mp3).permalink
      }

      post "/comments", params: params, headers: { 'X-Requested-With' => 'XMLHttpRequest' }

      expect(asset.reload.comments_count).to eq(0)
    end
  end

  it "loads tracks and profiles once for both columns of a user's comments" do
    member = users(:jamie_kiesl)
    received = comments(:public_non_spam_comment_to_another_user)
    made = Comment.create!(commenter: member, commentable: assets(:valid_mp3), body: "Another great song")

    queries = capture_queries { get user_comments_path(member) }

    expect(response).to be_successful
    page = Nokogiri::HTML(response.body)
    expect(page.at_css(".comments_columns #left").text).to include(received.body)
    expect(page.at_css(".comments_columns #right").text).to include(made.body)
    expect(queries.grep(/FROM `assets`/).size).to eq(1)
    expect(queries.grep(/FROM `profiles`/).size).to eq(1)
  end

  it "checks comment controls without fetching the track owner for each comment" do
    create_user_session(users(:joeblow))
    owner = users(:arthur)
    comment = comments(:public_comment_on_asset_by_user)

    queries = capture_queries { get "/comments" }

    expect(response).to be_successful
    expect(response.body).to include(comment.body)
    expect(response.body).not_to match_css("#comment_#{comment.id} .comment_controls")
    expect(queries.grep(/FROM `users` .*`users`\.`id` = #{owner.id} LIMIT 1/)).to be_empty
  end

  context "private comments made by user" do
    let(:comment) { comments(:private_comment_on_asset_by_user) }

    it "uses a separate page key for comments made pagination" do
      create_user_session(users(:sudara))
      21.times do |i|
        Comment.create!(
          commentable: assets(:valid_arthur_mp3),
          user: users(:arthur),
          commenter: users(:henri_willig),
          body: "private made pagination #{i}",
          private: true
        )
      end

      get user_comments_path('henri_willig')

      expect(response.body).to include("page_made=2")
    end

    it "is visible to user who made the comment on their comment page" do
      create_user_session(users(:henri_willig))
      get user_comments_path('henri_willig')

      expect(response.body).to include(comment.body)
    end

    it "is visible to admin" do
      create_user_session(users(:sudara))
      get user_comments_path('henri_willig')

      expect(response.body).to include(comment.body)
    end

    it "is visible to mod" do
      create_user_session(users(:sandbags))
      get user_comments_path('henri_willig')

      expect(response.body).to include(comment.body)
    end

    it "is not visible to guest" do
      get user_comments_path('henri_willig')

      expect(response.body).not_to include(comment.body)
    end

    it "is not visible to normal user" do
      create_user_session(users(:joeblow))
      get user_comments_path('henri_willig')

      expect(response.body).not_to include(comment.body)
    end
  end

  context "private comments received by user" do
    let(:comment) { comments(:private_comment_on_asset_by_guest) }

    it "is visible to track owner" do
      create_user_session(users(:arthur))
      get user_comments_path('arthur')

      expect(response.body).to include(comment.body)
    end

    it "is visible to admin" do
      create_user_session(users(:sudara))
      get user_comments_path('arthur')

      expect(response.body).to include(comment.body)
    end

    it "is visible to mod" do
      create_user_session(users(:sandbags))
      get user_comments_path('arthur')

      expect(response.body).to include(comment.body)
    end

    it "is not visible to guest" do
      get user_comments_path('arthur')

      expect(response.body).not_to include(comment.body)
    end

    it "is not visible to other user" do
      create_user_session(users(:henri_willig))
      get user_comments_path('arthur')

      expect(response.body).not_to include(comment.body)
    end
  end

  context "private comments on overall index" do
    let(:comment) { comments(:private_comment_on_asset_by_user) }

    it "uses a separate page key for spam pagination" do
      create_user_session(users(:sudara))
      21.times do |i|
        Comment.create!(
          commentable: assets(:valid_arthur_mp3),
          user: users(:arthur),
          commenter: users(:henri_willig),
          body: "spam pagination #{i}",
          is_spam: true,
          deleted_at: Time.current
        )
      end

      get "/comments"

      expect(response.body).to include("page_spam=2")
      expect(response.body).to include("spam pagination 20")
    end

    it "is not visible to receiver of the private comment" do
      create_user_session(users(:arthur))
      get "/comments"

      expect(response.body).not_to include(comment.body)
    end

    it "is visible to admin" do
      create_user_session(users(:sudara))
      get "/comments"

      expect(response.body).to include(comment.body)
    end

    it "is visible to mod" do
      create_user_session(users(:sandbags))
      get "/comments"

      expect(response.body).to include(comment.body)
    end

    it "is not visible to guest" do
      get "/comments"

      expect(response.body).not_to include(comment.body)
    end

    it "is not visible to other user" do
      create_user_session(users(:henri_willig))
      get "/comments"

      expect(response.body).not_to include(comment.body)
    end
  end

  context "deleting" do
    it "is not possible by a guest" do
      comment = comments(:public_comment_on_asset_by_user)
      delete(comment_path(comment))
      expect(response).to redirect_to('/login')
    end

    it "by the comment recepient" do
      create_user_session(users(:arthur))
      comment = comments(:public_comment_on_asset_by_user)
      delete(comment_path(comment))
      expect(response).to have_http_status(303)
    end
  end

  context "marking a comment as spam" do
    it "is not possible by a guest" do
      akismet_stub_submit_spam
      comment = comments(:public_comment_on_asset_by_user)
      put spam_user_track_comment_path(users(:arthur), comment.commentable, comment)

      expect(response).to redirect_to('/login')
      expect(Comment.find(comment.id).is_spam).to be false
    end

    it "is possible by the comment recepient if it's a user comment" do
      akismet_stub_submit_spam
      create_user_session(users(:arthur))
      comment = comments(:public_comment_on_asset_by_user)
      put spam_user_track_comment_path(users(:arthur), comment.commentable, comment)
      expect(response).to have_http_status(303)
      expect(Comment.with_deleted.find(comment.id).is_spam).to be true
      expect(flash[:ok]).to eq('We marked that comment as spam')
    end

    it "is possible by the comment recepient if it's a guest comment" do
      akismet_stub_submit_spam
      create_user_session(users(:arthur))
      comment = comments(:public_comment_on_asset_by_guest)
      expect(comment.valid?).to be true
      put spam_user_track_comment_path(users(:arthur), comment.commentable, comment)
      expect(response).to have_http_status(303)
      expect(Comment.with_deleted.find(comment.id).is_spam).to be true
      expect(flash[:ok]).to eq('We marked that comment as spam')
    end
  end

  context "unspamming a comment" do
    it "is not possible by a guest" do
      akismet_stub_submit_ham
      comment = comments(:public_comment_on_asset_by_user)
      put unspam_user_track_comment_path(users(:arthur), comment.commentable, comment)

      expect(response).to redirect_to('/login')
      expect(Comment.find(comment.id).is_spam).to be false
    end

    it "is possible by the comment recepient if it's a user comment" do
      akismet_stub_submit_ham
      akismet_stub_submit_spam
      create_user_session(users(:arthur))
      comment = comments(:public_comment_on_asset_by_user)
      comment.spam! # make it spam first
      comment.is_spam = true
      put unspam_user_track_comment_path(users(:arthur), comment.commentable, comment)
      expect(response).to have_http_status(303)
      expect(Comment.find(comment.id).is_spam).to be false
      expect(flash[:ok]).to eq('We un-spammed and made that comment public')
    end

    it "is possible by the comment recepient if it's a guest comment" do
      akismet_stub_submit_ham
      akismet_stub_submit_spam
      create_user_session(users(:arthur))
      comment = comments(:public_comment_on_asset_by_guest)
      comment.spam! # make it spam first
      comment.is_spam = true
      put unspam_user_track_comment_path(users(:arthur), comment.commentable, comment)
      expect(response).to have_http_status(303)
      expect(Comment.with_deleted.find(comment.id).is_spam).to be false
      expect(flash[:ok]).to eq('We un-spammed and made that comment public')
    end
  end
end
