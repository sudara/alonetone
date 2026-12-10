# frozen_string_literal: true

class User < ApplicationRecord
  module Findability
    extend ActiveSupport::Concern

    SORTS_RANKED_BY_LISTENS = %w[most_listened_to dedicated_listeners].freeze

    module ClassMethods
      def currently_online
         User.where(["last_request_at > ?", Time.now.utc - 15.minutes])
      end

      def conditions_by_like(value)
        conditions = ['users.display_name', 'users.login', 'profiles.bio', 'profiles.city', 'profiles.country'].collect do |c|
          "#{c} LIKE " + ActiveRecord::Base.connection.quote("%#{value}%")
        end
        where(conditions.join(" OR "))
      end

      def search(query, options = {})
        with_scope find: { conditions: build_search_conditions(query) } do
          find :all, options
        end
      end

      def build_search_conditions(query)
        query && ['LOWER(display_name) LIKE :q OR LOWER(login) LIKE :q', { q: "%#{query}%" }]
      end

      # feeds the users/index subnav
      def paginate_by_params(params)
        available_sortings = %w[last_uploaded patrons new_artists monster_uploaders]
        params[:sort] = 'last_seen' if !params[:sort].present? || !available_sortings.include?(params[:sort])
        send(params[:sort])
      end

      def ranked_by_listens?(sort)
        SORTS_RANKED_BY_LISTENS.include?(sort)
      end

      # The ranking reads a month of listens, which is too slow to run for each page view
      def ids_ranked_by_listens(sort)
        return [] unless ranked_by_listens?(sort)

        Rails.cache.fetch("users/ids_ranked_by/#{sort}", expires_in: 1.hour) { send(sort).pluck(:id) }
      end

      protected

      # needed to map incoming params to scopes
      def last_seen
        recently_seen
      end

      def patrons
        joins(:patron).preload(:patron).reorder('patrons.created_at DESC')
      end

      def recently_joined
        activated
      end

      def new_artists
        musicians.reorder('users.created_at DESC')
      end

      def most_listened_to
        left_joins(:track_plays).group('users.id')
          .order('COUNT(listens.id) DESC')
          .where('listens.created_at > ?', 1.month.ago)
      end

      def monster_uploaders
        musicians.reorder('users.assets_count DESC')
      end

      def last_uploaded
        where.not(last_uploaded_at: nil).reorder(last_uploaded_at: :desc, id: :desc)
      end

      def dedicated_listeners
        left_joins(:listens).group('users.id')
          .order('COUNT(listens.id) DESC')
          .where('listens.created_at > ?', 1.month.ago)
      end
    end
  end
end
