class ListensController < ApplicationController
  include Listens

  before_action :find_user, only: [:index]
  before_action :find_listen_history, only: [:index]

  def index; end

  def create
    @asset = Asset.find(params[:id])
    register_listen(@asset)
    head :ok
  end

  protected

  def find_listen_history
    @listens_pagy, @listens = pagy(listening_history, page_key: 'listens_page', limit: 10)
    # A join to assets here makes MySQL look up the asset of every listen for the page count
    @listens = @listens.select(&:asset)
    return unless current_user_is_admin_or_owner?(@user)

    @track_plays_pagy, @track_plays = pagy(@user.track_plays, page_key: 'track_plays_page', limit: 10)
  end

  def listening_history
    # Sorted by created_at, MySQL walks the whole created_at index to find one listener's rows
    @user.listens.reorder(id: :desc)
      .preload(asset: { user: [:profile, :settings, { avatar_image_attachment: :blob }] })
  end
end
