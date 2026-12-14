require "rails_helper"

RSpec.describe "Site footer", type: :request do
  it "shows who posted last in each forum topic, with the time for the new-post marker" do
    topic = ForumTopics::Topic.new(
      title: "Do you play out?",
      url: "https://forum.alonetone.com/t/do-you-play-out/136",
      last_poster: "marieh",
      last_poster_url: "https://forum.alonetone.com/u/marieh",
      last_posted_at: Time.utc(2026, 12, 14, 20, 49, 28.936r)
    )
    allow(ForumTopics).to receive(:latest).and_return([topic])

    create_user_session(users(:arthur))
    get "/about"

    topic_item = Nokogiri::HTML(response.body).at_css('li[data-forum-topics-target="topic"]')
    expect(topic_item["data-last-posted-at"]).to eq("2026-12-14T20:49:28.936Z")
    expect(topic_item.text.squish).to include("Do you play out? last post by marieh")
    expect(topic_item.at_css('a[href="https://forum.alonetone.com/u/marieh"]')).to be_present
  end
end
