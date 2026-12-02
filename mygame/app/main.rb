require 'app/camera.rb'
require 'app/pursuer.rb'
require 'app/shooter.rb'

# Using samples/99_genre_arcade/twinstick as a starting point
# samples/07_advanced_rendering/07_simple_camera
# samples/07_advanced_rendering/07_shake_camera
# samples/07_advanced_rendering/10_camera_and_large_map
# perlin noise sample
# box collision 3

# Design goal: high speed but rewards thinking 2 seconds ahead instead of fast
# reflexes. Reflexes are rewarded but focus needs to be on entering a flow
# state via constant moderation of how much information the player is presented
# with so that their mental picture of the next few seconds is able to be
# updated.

# Problem: player needs to be able to see what's coming in their direction
# of travel if travelling at high speed.
# Possible solution: inspired by Sorath; Devil Daggers and HYPER DEMON. Warp
# the camera's POV based on combination of velocity and acceleration.
# this is gonna be interesting to pull off

class Game
  attr_dr
  attr_accessor :time_factor, :world, :enemies, :bullets

  def initialize args
    # @on_screen_gamepad_left = OnScreenGamepad.new args.inputs, side: :left
    # @on_screen_gamepad_right = OnScreenGamepad.new args.inputs, side: :right
    reset_game
    # perlin_
  end

  def reset_game
    $world  = { w: 1280, h: 720, tiles: [] }
    @time_factor = 1.0
    $squad_size = 4
    $squad_id = 0
    @player = { x: 0, y: 0, w: 20, h: 20,
                anchor_x: 0.5,
                anchor_y: 0.5,
                path: 'sprites/circle/solid.png',
                r: 50, g: 255, b: 50,
                # vx: 0,
                # vy: 0,
                velocity: {x: 0, y: 0},
                aim_dir: { x: 0, y: 0},
                aim_deviation: 1.5, # should be half the cone
                health: 10,
                health_perc: 1.0,
                cooldown: 0,
                boost_cooldown: 0,
                score: 0,
                # rotation: 90.to_radians 
              }
    # camera x and y correspond to the player's position on camera
    # @camera = { x: 640, y: 360, scale: 1.0 }
    @camera = Camera.new
    @spawn_timer = 0
    @enemies = []
    @bullets = []
    @effects = []
    $map_loaded = false
    @camera_matrix = nil
    @world_matrix = nil
    @camera.update_matrices!
  end

  def tick
    # @on_screen_gamepad_left.tick
    # @on_screen_gamepad_right.tick
    # generate_collision_test_map unless $map_loaded
    # generate_perlin_map unless $map_loaded
    generate_blank_map unless $map_loaded
    @cursor_in_scene = calc_cursor_in_scene
    calc_player
    calc_enemies
    calc_attacks
    calc_effects
    calc_camera
    render
    calc_game_over
    # input_edit_map
  end

  def calc_game_over
    if @player.health < 0
      reset_game
    end
  end

  def generate_collision_test_map
    $world  = { w: 400, h: 400,
                tile_size: 32,
                tiles: [] }
    # place_tile({ x: 6, y: 3 })
    place_tile({ x: 6, y: 4 })
    # place_tile({ x: 6, y: 5 })
    # place_tile({ x: 6, y: 6 })
    # place_tile({ x: 6, y: 7 })
    # place_tile({ x: 6, y: 8 })
    # place_tile({ x: 7, y: 3 })
    # place_tile({ x: 7, y: 4 })
    # place_tile({ x: 7, y: 5 })
    # place_tile({ x: 7, y: 6 })
    # place_tile({ x: 7, y: 7 })
    # place_tile({ x: 7, y: 8 })
    recompute_tiles
    $map_loaded = true
  end

  def generate_blank_map
    $world  = { w: 1280, h: 720,
                tile_size: 32,
                tiles: [], floor_tiles: [] 
              }
    recompute_tiles
    compute_floor
    $map_loaded = true;
  end

  def generate_perlin_map
    $world  = { w: 2400, h: 1200,
                tile_size: 32,
                tiles: [] }
    tile_width = $world.w.idiv($world.tile_size)
    tile_height = $world.h.idiv($world.tile_size)
    tile_width.times do |x|
      tile_height.times do |y|
        ordinal = { x: x , y: y }
        normalized_x = (x - $world.w.idiv(2)).fdiv($world.w)
        normalized_y = (y - $world.h.idiv(2)).fdiv($world.h)
        normalized_z = 0
        lacunarity = 7.0
        gain = 0.6
        offset = 1.0
        octaves = 6
        result = Geometry.perlin_ridge_noise( normalized_x,
                                              normalized_y,
                                              normalized_z,
                                              lacunarity,
                                              gain,
                                              offset,
                                              octaves)
        if result > 0.55
          place_tile ordinal
        end
      end
    end
    recompute_tiles
    $map_loaded = true;
  end

  def input_edit_map
    state.mouse_held = true  if inputs.mouse.down
    state.mouse_held = false if inputs.mouse.up

    return unless state.mouse_held

    cursor_in_scene = calc_cursor_in_scene

    ordinal = { x: (cursor_in_scene.x.idiv $world.tile_size),
                y: (cursor_in_scene.y.idiv $world.tile_size) }

    place_tile ordinal
    recompute_tiles
  end

  def place_tile ordinal
    found = find_tile ordinal
    if !found
      $world.tiles << state.new_entity(:tile).merge(ordinal)
    end
  end

  def compute_floor
    tile_x = -$world.w.idiv($world.tile_size).idiv(2)
    tile_y = -$world.h.idiv($world.tile_size).idiv(2)
    $world.w.idiv($world.tile_size).times do
      tile_x += 1
      tile_y = -$world.h.idiv($world.tile_size).idiv(2)
      $world.h.idiv($world.tile_size).times do
        tile_y += 1
        $world.floor_tiles << {
          x: tile_x * $world.tile_size, y: tile_y * $world.tile_size, 
          w: $world.tile_size, h: $world.tile_size,
          path: 'sprites/tile/Town_Tiles_01.png',
          tile_x: 448, tile_y: 32, tile_w: 32, tile_h: 32,
          r: 128, g: 128, b: 200
        }
      end
    end
  end

  def recompute_tiles
    $world.tiles.each do |t|
      t.w = $world.tile_size
      t.h = $world.tile_size
      t.neighbors = tile_neighbors t, $world.tiles

      t.rect = {x: t.x * $world.tile_size,
                y: t.y * $world.tile_size,
                w: $world.tile_size,
                h: $world.tile_size}.to_hash

      sprite_sub_path = t.neighbors.mask.map { |m| flip_bit m }.join("")

      t.sprite = {
        x: t.x * $world.tile_size,
        y: t.y * $world.tile_size,
        w: $world.tile_size,
        h: $world.tile_size,
        path: "sprites/tile/wall-#{sprite_sub_path}.png"
      }
    end
  end

  def flip_bit bit
    return 0 if bit == 1
    return 1
  end

  def find_tile ordinal
    $world.tiles.find { |t| t.x == ordinal.x && t.y == ordinal.y }
  end

  def find_tiles &block
    $world.tiles.find_all(&block)
  end

  def find_colliding_tile tiles, target
    tiles.find { |t| t.rect.intersect_rect? target }
  end

  def tile_neighbors tile, other_points
    t = find_tile x: tile.x + 0, y: tile.y + 1
    r = find_tile x: tile.x + 1, y: tile.y + 0
    b = find_tile x: tile.x + 0, y: tile.y - 1
    l = find_tile x: tile.x - 1, y: tile.y + 0

    tile_t, tile_r, tile_b, tile_l = 0

    tile_t = 1 if t
    tile_r = 1 if r
    tile_b = 1 if b
    tile_l = 1 if l

    state.new_entity(:neighbors).merge({mask: [tile_t, tile_r, tile_b, tile_l],
                                 t:    t ? :some : :none,
                                 b:    b ? :some : :none,
                                 l:    l ? :some : :none,
                                 r:    r ? :some : :none})
  end

  def health_progress_bar_primitives

  end

  def calc_cursor_in_scene
    @camera.rect_to_world_space inputs.mouse.rect
    # result = { x: @player.x + (inputs.mouse.x - @camera.x),
    #           y: @player.y + (inputs.mouse.y - @camera.y)}
    # return result
  end

  def calc_enemies
    spawn_enemies
    move_enemies
  end

  def spawn_enemies
    @spawn_timer -= 1 * time_factor
    return if @spawn_timer > 0

    angle = rand 360
    enemy_xpos = @player.x + angle.vector_x * 1000
    enemy_ypos = @player.y + angle.vector_y * 1000
    # puts("spawning #{enemy_xpos}, #{enemy_ypos}")
    ordinal = {x: enemy_xpos, y: enemy_ypos}
    num_spawned = 0
    angle += 90
    $squad_size.times do
      # new_enemy = Pursuer.new(ordinal, $squad_id)
      new_enemy = Shooter.new(ordinal, $squad_id)
      @enemies << new_enemy
      # puts("spawning #{new_enemy}")
      delta_x = 50.0 * Numeric.rand(1..4) * angle.vector_x
      delta_y = 50.0 * Numeric.rand(1..4) * angle.vector_y
      # delta_y += 50.0 * Numeric.rand(-1..2) * angle.vector_y while (delta_x == 0.0 && delta_y == delta_x)
      ordinal.x += delta_x
      ordinal.y += delta_y
    end
    $squad_id += 1
    @spawn_timer = 4.seconds
    # @enemies << {
    #   x: 600 + angle.vector_x * 800,
    #   y: 320 + angle.vector_y * 800,
    #   w: 80, h: 80, path: "sprites/circle/solid.png",
    #   r: 128 + rand(128), g: 128 + rand(128), b: 128 + rand(128)
    # }
  end

  def move_enemies
    @enemies.each do |enemy|
      enemy.update @player, $game
      enemy.x += enemy.velocity.x * @time_factor
      enemy.y += enemy.velocity.y * @time_factor
    end
  end

  def calc_player
    if inputs.mouse.button_right
      @time_factor -= 0.024 unless @time_factor <= 0.15
      # @time_factor = @time_factor.lerp(0.3, 0.1, tolerance: 0.0001) unless @time_factor >= 0.3
    end
    if !inputs.mouse.button_right
      # @time_factor += @time_factor.lerp(0.3, 0.1, tolerance: 0.0001) unless @time_factor >= 0.3
      @time_factor += 0.03 unless @time_factor >= 1.0
      @time_factor.clamp 0.0, 1.0
    end
    if inputs.keyboard.key_down.minus
      @camera.target_scale *= 0.9
    elsif inputs.keyboard.key_down.equal
      @camera.target_scale *= 1.1
    end
    # TODO if collision issues due to velocity:
    #   consider using the quarter-step collision logic 
    #   in the matrix camera w/rotation sample file
    calc_player_v
    calc_player_rect
    calc_player_aim
    calc_below
    calc_left
    calc_right
    calc_above
    move_player
    fire_player
  end

  def calc_player_aim
    dir = { x: @cursor_in_scene.x - @player.x, y: @cursor_in_scene.y - @player.y }
    dir = Geometry.vec2_normalize dir
    @player.aim_dir = dir unless dir == nil
  end
  
  def calc_player_rect
    @player.rect      = current_player_rect
    @player.next_rect = @player.rect.merge x: @player.x + @player.velocity.x,
                                         y: @player.y + @player.velocity.y
    @player.prev_rect = @player.rect.merge x: @player.x - @player.velocity.x,
                                         y: @player.y - @player.velocity.y
  end

  def calc_below
    return unless @player.velocity.y < 0
    tiles_below = find_tiles { |t| t.rect.top <= @player.prev_rect.y }
    collision = find_colliding_tile tiles_below, (@player.rect.merge y: @player.next_rect.y)
    return unless collision
    @player.y  = collision.rect.top + (@player.rect.h * 0.5)
    @player.velocity.y = 0
  end

  def calc_left
    return unless @player.velocity.x < 0
    tiles_left = find_tiles { |t| t.rect.right <= @player.prev_rect.x }
    # puts("player prev rect")
    # puts(@player.prev_rect)
    # puts("player prev rect left")
    # puts(@player.prev_rect.left)
    collision = find_colliding_tile tiles_left, (@player.rect.merge x: @player.next_rect.x)
    # puts(collision)
    return unless collision
    # puts("colliding left")
    @player.x  = collision.rect.right + (@player.rect.w * 0.5)
    @player.velocity.x = 0
  end

  def calc_right
    return unless @player.velocity.x > 0
    # puts("player prev rect")
    # puts(@player.prev_rect)
    # puts("player prev rect right")
    # puts(@player.prev_rect.right)
    tiles_right = find_tiles { |t| t.rect.left >= @player.prev_rect.x }
    # puts("right collision check; tiles:")
    # puts(tiles_right)
    # puts("player rect")
    # puts(@player.rect)
    # puts("player next rect")
    # puts(@player.rect.merge x: @player.next_rect.x)
    collision = find_colliding_tile tiles_right, (@player.rect.merge x: @player.next_rect.x)
    # puts(collision)
    return unless collision
    # puts("colliding right")
    @player.x  = collision.rect.left - (@player.rect.w * 0.5)
    @player.velocity.x = 0
  end

  def calc_above
    return unless @player.velocity.y > 0
    tiles_above = find_tiles { |t| t.rect.y >= @player.prev_rect.y }
    collision = find_colliding_tile tiles_above, (@player.rect.merge y: @player.next_rect.y)
    # puts(collision)
    return unless collision
    @player.velocity.y = 0
    @player.y  = collision.rect.bottom - (@player.rect.h * 0.5)
  end

  def calc_player_v
    dir = inputs.keyboard.directional_vector_wasd
          # || inputs.controller_one.directional_vector_left_analog_cardinal
          # || @on_screen_gamepad_left.dpad_vector

    # return if !dir

    boost = 1.0;
    @player.boost_cooldown -= 1.0 * time_factor;

    if inputs.keyboard.key_down.left_shift && @player.boost_cooldown <= 0
      boost = 50.0;
      boost_cooldown = 120;
    end

    if dir
      # @player.velocity.x += dir.x * 0.75 * boost * time_factor
      # @player.velocity.y += dir.y * 0.75 * boost * time_factor
      @player.velocity = Geometry.vec2_add(
        @player.velocity, 
        Geometry.vec2_scale(dir, 0.75 * boost * time_factor))
    end

    friction_factor = 0.13;

    if inputs.keyboard.key_held.space
      friction_factor = 0.0;
    end

    # @player.vx = @player.vx * (1.0 - friction_factor * time_factor)
    # @player.vy = @player.vy * (1.0 - friction_factor * time_factor)
    @player.velocity = Geometry.vec2_scale(@player.velocity, 1.0 - friction_factor * time_factor)
  end

  # Idea: normal movement doesn't work when boost mode is enabled?
  # idea: movement works differently in boost mode?
  # or do we just clamp the max speed attainable with walking?
  def move_player
    @player.x += @player.velocity.x * @time_factor
    @player.y += @player.velocity.y * @time_factor
    # @player.x = @player.x.clamp @player.w * 0.5, $world.w - (@player.w * 0.5)
    # @player.y = @player.y.clamp @player.h * 0.5, $world.h - (@player.h * 0.5)
  end

  def fire_player

    @player.aim_deviation -= 0.05 * @time_factor unless @player.aim_deviation < 0.2

    @player.aim_deviation = 0.2 if @player.aim_deviation < 0.2

    # dir = inputs.keyboard.directional_vector_arrow ||
    #       inputs.controller_one.directional_vector_right_analog_cardinal
    #       # || @on_screen_gamepad_right.dpad_vector

    @player.cooldown -= 1 * @time_factor

    return if @player.cooldown > 0
    return if !inputs.mouse.button_left
    # outputs.debug << "this is a debug output"

    bullet_speed = 60.0
    player_momentum_quotient = 5.0
    bullet_angle = Geometry.vec2_angle(@player.aim_dir) + Numeric.rand((@player.aim_deviation * -1.0)..@player.aim_deviation)
    bullet_dir = Geometry.angle_vec2(bullet_angle)
    bullet = {
      x: @player.x + @player.w * bullet_dir.x * 0.5,
      y: @player.y + @player.h * bullet_dir.y * 0.5,
      anchor_x: 0.5, anchor_y: 0.5,
      w: 5, h: 5, path: "sprites/circle/solid.png", r: 232, g: 232, b: 232,
      vx: bullet_dir.x * bullet_speed + @player.velocity.x / player_momentum_quotient,
      vy: bullet_dir.y * bullet_speed + @player.velocity.y / player_momentum_quotient,
      lifetime: 3.seconds, faction: :player
    }
    bullet_vel = { x: bullet.vx, y: bullet.vy }
    bullet_speed = Geometry.vec2_magnitude(bullet_vel)
    bullet.tracer = {
                x: bullet.x,
                y: bullet.y,
                anchor_x: 1.0, anchor_y: 0.5,
                angle: Geometry.vec2_angle(bullet_vel),
                angle_anchor_x: 1.0, angle_anchor_y: 0.5,
                # rotation: (Geometry.vec2_angle(bullet_vel) + 90).to_radians,
                w: 1.5 * bullet_speed, h: 5, path: "sprites/circle/solid.png", r: 255, g: 255, b: 96, a: 120
              }
    # print dir
    @bullets << bullet

    @player.aim_deviation = @player.aim_deviation.lerp(10.0, 0.05)

    # @player.velocity.x += bullet_dir.x * 2.0 * -1
    # @player.velocity.y += bullet_dir.y * 2.0 * -1
    @player.velocity = Geometry.vec2_add(@player.velocity, Geometry.vec2_scale(bullet_dir, 2.0 * -1.0))
    @player.cooldown = 5
  end

  def calc_attacks
    move_bullets
    damage_calc
  end

  def move_bullets
    @bullets.each do |bullet|
      bullet.x += bullet.vx * @time_factor
      bullet.y += bullet.vy * @time_factor
    end

    # @bullets.reject! do |bullet|
    #   bullet.x < -100 || bullet.y < -100 || bullet.x > $world.w + 100 || bullet.y > $world.h + 100
    # end

    @bullets.reject! do |bullet|
      bullet.lifetime < 0
    end

    @bullets.each do |bullet|
      bullet_vel = { x: bullet.vx, y: bullet.vy }
      bullet_speed = Geometry.vec2_magnitude(bullet_vel)
      bullet.tracer.x = bullet.x
      bullet.tracer.y = bullet.y
      bullet.tracer.angle = Geometry.vec2_angle(bullet_vel)
      # bullet.tracer.rotation = (bullet.tracer.angle + 90).to_radians
      bullet.tracer.w = 2.0 * bullet_speed
      bullet.lifetime -= 1 * time_factor
    end
  end

  def damage_calc
    enemy_collision = Geometry.find_intersect_rect(@player, (@enemies.reject { |e| e.is_a? Shooter } ))
    if enemy_collision
      kill_enemy enemy_collision
      @player.health -= 1
    end

    @bullets.each do |bullet|
      if bullet.faction == :player
        enemy_death_loc = Geometry.find_intersect_rect(bullet, @enemies)
        next if !enemy_death_loc
        bullet_impact bullet
        kill_enemy enemy_death_loc
        # bullet.kills ||= 0
        # bullet.kills += 1
        bullet.killed ||= true
        # @player.score += bullet.kills
        # @spawn_timer -= 3.0
        # @player.health += 1 if @player.health < 10 && bullet.kills > 1
        # @time_factor = 0.0
      elsif bullet.faction == :enemy
        player_damage_loc = Geometry.find_intersect_rect(bullet, @player)
        next if !player_damage_loc

        bullet_impact bullet
        bullet.killed ||= true
        @player.health -= 1
      end
    end
    @bullets.reject!{ |bullet| bullet.killed }

    @player.health_perc = @player.health_perc.lerp(@player.health.fdiv(10), 0.1)
  end

  def bullet_impact bullet
    Numeric.rand(3..5).times do 
      bullet_vel = { x: bullet.vx, y: bullet.vy }
      spark_angle = Geometry.vec2_angle(bullet_vel) + Numeric.rand(-20.0..20.0)
      spark_speed = Geometry.vec2_magnitude(bullet_vel) * Numeric.rand(0.15..0.25)
      @effects << spawn_spark(bullet, spark_angle, spark_speed)
    end
  end
  
  def kill_enemy enemy
    @effects << spawn_explosion(enemy)
    spawn_enemy_debris enemy
    @enemies.delete enemy
  end

  def spawn_enemy_debris enemy_death_loc
    Numeric.rand(2..6).times do 
      chunk_angle = Geometry.vec2_angle(enemy_death_loc.velocity) + Numeric.rand(-10.0..10.0)
      chunk_speed = Geometry.vec2_magnitude(enemy_death_loc.velocity) * Numeric.rand(0.7..0.8)
      @effects << spawn_chunk(enemy_death_loc, chunk_angle, chunk_speed)
    end
  end

  def current_player_rect
    { x: @player.x, y: @player.y, w: @player.w, h: @player.h, anchor_x: @player.anchor_x, anchor_y: @player.anchor_y}.to_hash
  end

  # helper method that gives the player's circle collision shape
  def player_hit_circ
    { x: @player.x + @player.w / 2,
      y: @player.y + @player.h / 2,
      radius: @player.w / 2 }
  end

  def calc_effects
    @effects.reject! { |e| 
      ((e[:type] == :explosion and e[:tick] >= 7) or
      (e[:type] == :spark and e[:a] <= 0) or
      (e[:type] == :debris and e[:a] <= 0))
    }
    @effects.each do |effect|
      case effect[:type]
      when :explosion
        effect[:tick] += 1.0 * time_factor
        effect[:tile_x] = 32 * effect[:tick].floor
      when :spark
        effect[:x] += effect[:dx] * time_factor
        effect[:y] += effect[:dy] * time_factor
        effect[:dx] *= 1.0 - 0.1 * time_factor
        effect[:dy] *= 1.0 - 0.1 * time_factor
        effect[:w] = effect[:spark_size] * Geometry.vec2_magnitude({x:effect[:dx], y:effect[:dy]}) * effect[:stretch_factor]
        effect[:r] = (effect[:r] - 0.5 * time_factor).clamp(0,255)
        effect[:g] = (effect[:g] - 1.0 * time_factor).clamp(0,255)
        effect[:b] = (effect[:b] - 1.0 * time_factor).clamp(0,255)
        if effect[:dx].abs < 1.0 and effect[:dy].abs < 1.0
          # effect[:a] -= 5.0 * time_factor
          effect[:a] = effect[:a].lerp(0, 0.08 * time_factor)
        else
          effect[:a] = effect[:a].lerp(0, 0.02 * time_factor)
        end
      when :debris
        effect[:x] += effect[:dx] * time_factor
        effect[:y] += effect[:dy] * time_factor
        effect[:dx] *= 1.0 - 0.1 * time_factor
        effect[:dy] *= 1.0 - 0.1 * time_factor
        effect[:r] = (effect[:r] - 0.5 * time_factor).clamp(0,255)
        effect[:g] = (effect[:g] - 1.0 * time_factor).clamp(0,255)
        effect[:b] = (effect[:b] - 1.0 * time_factor).clamp(0,255)
        if effect[:dx].abs and effect[:dy].abs < 1.0
          effect[:a] -= 5.0 * time_factor
        end
      end
    end
  end

  def spawn_explosion ordinal
    {
      x: ordinal.x, y: ordinal.y, w: 32, h:32,
      anchor_x: 0.5, anchor_y: 0.5,
      path: 'sprites/misc/explosion-sheet.png',
      tile_x: 0, tile_y: 0, tile_w: 32, tile_h: 32,
      tick: 0, type: :explosion
    }
  end

  def spawn_spark ordinal, angle, speed
    spark_size = 4 * rand() + 1
    stretch_factor = 2
    width = spark_size * speed * stretch_factor
    {
      x: ordinal.x + angle.vector_x * width * 0.25, y: ordinal.y + angle.vector_y * width * 0.25, w: spark_size * speed * stretch_factor, h: spark_size,
      dx: speed * angle.vector_x, dy: speed * angle.vector_y,
      angle: angle,
      r: 255, g: 125 + rand(111), b: rand(51), a: 255,
      anchor_x: 0.5, anchor_y: 0.0, angle_anchor_y: 0.0,
      path: 'sprites/circle/solid.png',
      type: :spark, stretch_factor: stretch_factor, spark_size: spark_size
    }
  end

  def spawn_chunk ordinal, angle, speed
    {
      x: ordinal.x, y: ordinal.y, w: 10, h:10,
      dx: speed * angle.vector_x, dy: speed * angle.vector_y,
      r: 125, g: rand(111), b: rand(111), a: 255,
      anchor_x: 0.5, anchor_y: 0.5,
      path: 'sprites/circle/solid.png',
      type: :debris
    }
  end

  # do I want everything to tell the camera what to do
  # ie camera behavior is emergent based on competing target weights
  # or do I create dedicated camera logic?
  def calc_camera
    @camera.target_x = @player.x
    @camera.target_y = @player.y

    target_x_offset = (@cursor_in_scene.x - @player.x)
    target_y_offset = (@cursor_in_scene.y - @player.y)
    @camera.target_x += target_x_offset.fdiv(2.0)
    @camera.target_y += target_y_offset.fdiv(2.0)

    # turning does the same thing, rotates the player, rotates the camera,
    # and invalidates the camera matrix
    # if inputs.keyboard.e
    #   @camera.target_rotation -= 0.05
    # elsif inputs.keyboard.q
    #   @camera.target_rotation += 0.05
    # end

    @camera.update_camera!
  end

    def render
    # cursor in scene is important for calculations, but final UI elements should render ON TOP of scene
    # this is important to avoid scaling the UI with the scene.
    # cursor_world_rect = calc_cursor_in_scene
    outputs.watch DR.current_framerate
    # outputs.watch @spawn_timer
    # outputs.watch cursor_world_rect
    # outputs.watch current_player_rect
    # guide_line_center = { 
    #                       x: @player.x, 
    #                       y: @player.y, 
    #                       x2: cursor_pos.x, 
    #                       y2: cursor_pos.y
    #                     }
    line_len = Geometry.distance({ x: @player.x, y: @player.y },@cursor_in_scene)

    aim_angle = Geometry.vec2_angle(@player.aim_dir)

    guide_left_dir = Geometry.angle_vec2(aim_angle + @player.aim_deviation)

    guide_line_left = {
                        x: @player.x + guide_left_dir.x * line_len * 0.5, 
                        y: @player.y + guide_left_dir.y * line_len * 0.5,
                        x2: @player.x + guide_left_dir.x * line_len * 1.2, 
                        y2: @player.y + guide_left_dir.y * line_len * 1.2,
                        r: 102, g: 255, b: 51
                      }

    guide_right_dir = Geometry.angle_vec2(aim_angle - @player.aim_deviation)

    guide_line_right = {
                        x: @player.x + guide_right_dir.x * line_len * 0.5, 
                        y: @player.y + guide_right_dir.y * line_len * 0.5,
                        x2: @player.x + guide_right_dir.x * line_len * 1.2, 
                        y2: @player.y + guide_right_dir.y * line_len * 1.2,
                        r: 102, g: 255, b: 51
                      }

    outputs[:scene].background_color = [30, 30, 30]

    outputs[:scene].w = Grid.allscreen_w
    outputs[:scene].h = Grid.allscreen_h
    
    camera_space_player = @camera.rect_to_camera_space(@player)
    outputs[:scene].sprites << $world.floor_tiles.map { |t| @camera.rect_to_camera_space(t)}
    # puts("#{@enemies.map { |e| e.getSprite}}")
    outputs[:scene].sprites << @effects.map { |e| @camera.rect_to_camera_space(e)}
    outputs[:scene].primitives << camera_space_player
    outputs[:scene].primitives << @enemies.map { |e| @camera.rect_to_camera_space(e.getSprite) }
    # puts("#{outputs[:scene].primitives}")

    outputs[:scene].sprites << @bullets.map { |b| @camera.rect_to_camera_space(b) }
    outputs[:scene].sprites << $world.tiles.map { |t| @camera.rect_to_camera_space(t.sprite) }
    outputs[:scene].sprites << @bullets.map { |b| @camera.rect_to_camera_space(b.tracer) }

    # outputs[:scene].lines << guide_line_center
    outputs[:scene].lines << @camera.line_to_camera_space(guide_line_left)
    outputs[:scene].lines << @camera.line_to_camera_space(guide_line_right)

    # scene_position = calc_scene_position
    outputs.sprites << { 
      x: 0, y: 0,
      w: Grid.allscreen_w, h: Grid.allscreen_h,
      path: :scene, anchor_x: 0.5, anchor_y: 0.5 }
    
    progress_bar = Geometry.rect(
      x: camera_space_player.x,
      y: camera_space_player.y + 30,
      w: 128,
      h: 16,
      anchor_x: 0.5,
      anchor_y: 0.5,
    ).merge(r: 0, g: 0, b: 0, path: :solid)

    health_area = Geometry.zoom_rect(rect: progress_bar, px: -8)
    current_health = { **health_area, w: health_area.w * @player.health_perc }

    outputs.primitives << progress_bar
    outputs.primitives << health_area.merge(r: 255, g: 255, b: 255, path: :solid)
    outputs.primitives << current_health.merge(r: 80, g: 155, b: 80, path: :solid)

    # outputs.lines << { x: 0, y: -360, h: 720, r: 255, g: 255, b: 255 }
    # outputs.lines << { x: -640, y: 0, w: 1280, r: 255, g: 255, b: 255 }

    # if DR.platform?(:touch)
    #   outputs.primitives << { x: 640, y: 720, text: "Finger on left side of screen to move. Finger on right side of screen to shoot.", anchor_x: 0.5, anchor_y: 1.5, r: 255, g: 255, b: 255 }
    # elsif inputs.last_active == :keyboard || inputs.last_active == :mouse
    #   outputs.primitives << { x: 640, y: 720, text: "WASD to move, Arrow Keys to shoot.", anchor_x: 0.5, anchor_y: 1.5, r: 255, g: 255, b: 255 }
    # elsif inputs.last_active == :controller
    #   outputs.primitives << { x: 640, y: 720, text: "Left Analog to move, Right Analog to shoot.", anchor_x: 0.5, anchor_y: 1.5, r: 255, g: 255, b: 255 }
    # end

    # outputs.primitives << @on_screen_gamepad_left.primitives
    # outputs.primitives << @on_screen_gamepad_right.primitives
  end

end

module Main
  def tick
    $game ||= Game.new args
    $game.args = args
    $game.tick
  end

  def boot
    $state = {}
    Grid.origin_center!
  end

  def reset
    $game = nil
  end
end

# On screen game pad implementation from DragonRuby's sample code
# class OnScreenGamepad
#   attr :inputs, :directional_vector, :directional_angle, :dpad_vector

#   def initialize inputs, side: :left
#     @side = side
#     @inputs = inputs
#   end

#   def tick
#     if finger
#       @joystick ||= {
#         center: { x: finger.x, y: finger.y },
#         a: 0
#       }
#       @joystick.distance = Geometry.distance(finger, @joystick.center)
#       @joystick.angle = Geometry.angle(finger, @joystick.center)
#       @joystick.vector = @joystick.angle.to_vector
#       if @joystick.distance > 160
#         @joystick.center.x = @joystick.center.x.lerp(finger.x + @joystick.vector.x * 160, 0.1)
#         @joystick.center.y = @joystick.center.y.lerp(finger.y + @joystick.vector.y * 160, 0.1)
#       end

#       perc = @joystick.distance.clamp(0, 48).fdiv(48)
#       @directional_angle = (@joystick.angle + 180) % 360

#       @directional_vector = {
#         x: @directional_angle.to_vector.x * perc ** 4,
#         y: @directional_angle.to_vector.y * perc ** 4,
#       }

#       if perc > 0.8
#         @dpad_vector = {
#           x: Geometry.angle_cardinal_vec2(@directional_angle).x,
#           y: Geometry.angle_cardinal_vec2(@directional_angle).y,
#         }
#       else
#         @dpad_vector = nil
#       end

#       @joystick.a = @joystick.a.lerp(128, 0.01)
#     elsif @joystick
#       @joystick.a = @joystick.a.lerp(0, 0.25)
#       @directional_vector = nil
#       @dpad_vector = nil
#       @joystick = nil if @joystick.a < 1
#     end
#   end

#   def joystick_primitive
#     return nil if !@joystick
#     {
#       **@joystick.center,
#       w: 64,
#       h: 64,
#       path: "sprites/circle/solid.png",
#       anchor_x: 0.5,
#       anchor_y: 0.5,
#       r: 255,
#       g: 255,
#       b: 255,
#       a: @joystick.a
#     }
#   end

#   def finger
#     if @side == :left
#       inputs.finger_left
#     else
#       inputs.finger_right
#     end
#   end

#   def direction_indicator_primitive
#     return nil if !finger
#     return nil if !@joystick

#     joystick_center = if @joystick.distance > 48
#                         { x: @joystick.center.x + 48 * -@joystick.vector.x,
#                           y: @joystick.center.y + 48 * -@joystick.vector.y }
#                       else
#                         finger
#                       end

#     {
#       x: joystick_center.x,
#       y: joystick_center.y,
#       w: 16,
#       h: 16,
#       path: "sprites/circle/solid.png",
#       r: 255,
#       g: 0,
#       b: 0,
#       a: @joystick.a,
#       anchor_x: 0.5,
#       anchor_y: 0.5
#     }
#   end

#   def primitives
#     [
#       joystick_primitive,
#       direction_indicator_primitive
#     ]
#   end
# end

DR.reset
