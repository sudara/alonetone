module Admin
  class BaseController < ApplicationController
    include Admin::Range

    layout 'admin'
    before_action :moderator_only

    private

    def same_ip_counts_for(users)
      User.where(current_login_ip: users.map(&:current_login_ip).compact).group(:current_login_ip).count
    end

    def admin_row_request?
      params[:row].to_s == 'true'
    end

    def turbo_stream_row_request?
      request.format.turbo_stream? && admin_row_request?
    end
  end
end
