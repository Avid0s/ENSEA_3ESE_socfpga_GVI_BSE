library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hdmi_casse_brique is
    port (
        clk_74m25  : in  std_logic;
        reset_n    : in  std_logic;
        paddle_x   : in  unsigned(10 downto 0); -- Player 1 (LEFT encoder)
        paddle2_x  : in  unsigned(10 downto 0); -- Player 2 (RIGHT encoder)
        launch_p1  : in  std_logic;             -- Active-low Player 1 button (LEFT_PB)
        launch_p2  : in  std_logic;             -- Active-low Player 2 button (RIGHT_PB)
        hdmi_clk   : out std_logic;
        hdmi_hs    : out std_logic;
        hdmi_vs    : out std_logic;
        hdmi_de    : out std_logic;
        hdmi_d     : out std_logic_vector(23 downto 0) -- R[23:16], G[15:8], B[7:0]
    );
end entity hdmi_casse_brique;

architecture rtl of hdmi_casse_brique is

    -- 720p @ 60Hz timing constants (74.25 MHz pixel clock)
    constant H_ACTIVE : integer := 1280;
    constant H_FP     : integer := 110;
    constant H_SYNC   : integer := 40;
    constant H_BP     : integer := 220;
    constant H_TOTAL  : integer := H_ACTIVE + H_FP + H_SYNC + H_BP; -- 1650

    constant V_ACTIVE : integer := 720;
    constant V_FP     : integer := 5;
    constant V_SYNC   : integer := 5;
    constant V_BP     : integer := 20;
    constant V_TOTAL  : integer := V_ACTIVE + V_FP + V_SYNC + V_BP; -- 750

    signal h_cnt : integer range 0 to H_TOTAL - 1 := 0;
    signal v_cnt : integer range 0 to V_TOTAL - 1 := 0;

    -- Shared paddle/ball dimensions (1P & 2P)
    constant PADDLE_W : integer := 160;
    constant PADDLE_H : integer := 20;
    constant PADDLE_Y : integer := 660;
    constant BALL_SZ  : integer := 16;

    -- VS vertical paddle dimensions
    constant VS_PAD_W  : integer := 20;
    constant VS_PAD_H  : integer := 140;
    constant VS_P1_X   : integer := 40;
    constant VS_P2_X   : integer := 1220;

    -- Menu block geometry (3 buttons centered)
    constant MENU_Y0    : integer := 270;
    constant MENU_Y1    : integer := 450;
    constant MENU_1P_X0 : integer := 140;
    constant MENU_1P_X1 : integer := 400;
    constant MENU_2P_X0 : integer := 510;
    constant MENU_2P_X1 : integer := 770;
    constant MENU_VS_X0 : integer := 880;
    constant MENU_VS_X1 : integer := 1140;

    -- Brick grid geometry for 1P/2P (5 rows x 10 cols = 50 bricks)
    constant BRICK_COLS   : integer := 10;
    constant BRICK_ROWS   : integer := 5;
    constant BRICK_X0     : integer := 60;
    constant BRICK_Y0     : integer := 80;
    constant BRICK_W      : integer := 108;
    constant BRICK_H      : integer := 24;
    constant BRICK_STEP_X : integer := 116;
    constant BRICK_STEP_Y : integer := 30;

    -- Vertical brick grid geometry for VS (10 rows x 5 cols = 50 bricks)
    constant VS_COLS   : integer := 5;
    constant VS_ROWS   : integer := 10;
    constant VS_X0     : integer := 568; -- Centered horizontally
    constant VS_Y0     : integer := 60;
    constant VS_BW     : integer := 24;
    constant VS_BH     : integer := 54;
    constant VS_STEP_X : integer := 30;
    constant VS_STEP_Y : integer := 60;

    constant RESPAWN_FRAMES : integer := 600; -- 10 seconds @ 60 Hz

    -- 1 = brick intact, 0 = brick destroyed (50 bricks total)
    signal bricks : std_logic_vector(49 downto 0) := (others => '1');

    -- Game state machine
    type game_state_t is (STATE_MENU, STATE_PLAY, STATE_VS);
    signal game_state : game_state_t := STATE_MENU;
    signal two_player : boolean := false;
    signal menu_sel   : integer range 1 to 3 := 1; -- 1 = "1P", 2 = "2P", 3 = "VS"

    -- Ball 1 (White in 1P/2P, Blue for P1 in VS)
    signal ball_x       : integer range 0 to H_ACTIVE - 1 := 640;
    signal ball_y       : integer range 0 to V_ACTIVE - 1 := PADDLE_Y - BALL_SZ - 2;
    signal ball_dx      : integer := 5;
    signal ball_dy      : integer := -5;
    signal ball_waiting : boolean := true;
    signal ball_owner   : integer range 1 to 2 := 1;

    -- Ball 2 (Pink for P2 in VS)
    signal b2_x       : integer range 0 to H_ACTIVE - 1 := VS_P2_X - BALL_SZ - 4;
    signal b2_y       : integer range 0 to V_ACTIVE - 1 := 360;
    signal b2_dx      : integer := -5;
    signal b2_dy      : integer := 4;
    signal b2_waiting : boolean := true;

    -- Shared lives/score (1P/2P) and individual scores (VS)
    signal lives    : integer range 0 to 3 := 3;
    signal score    : integer range 0 to 999 := 0;
    signal p1_score : integer range 0 to 99 := 0;
    signal p2_score : integer range 0 to 99 := 0;

    -- Random respawn timer + 16-bit LFSR
    signal respawn_cnt : integer range 0 to RESPAWN_FRAMES := 0;
    signal lfsr        : std_logic_vector(15 downto 0) := x"ACE1";

    -- 2-FF synchronizers + previous-frame state for falling-edge detection
    signal btn1_s0, btn1_s1, btn1_prev : std_logic := '1';
    signal btn2_s0, btn2_s1, btn2_prev : std_logic := '1';

    signal pad1_x_clamped : integer range 0 to H_ACTIVE - PADDLE_W := 360;
    signal pad2_x_clamped : integer range 0 to H_ACTIVE - PADDLE_W := 760;
    signal pad1_y_clamped : integer range 0 to V_ACTIVE - VS_PAD_H := 290;
    signal pad2_y_clamped : integer range 0 to V_ACTIVE - VS_PAD_H := 290;

    -- Helper function: draw a 20x36 7-segment digit at (lx, ly)
    function seg7_pixel(digit : integer; lx : integer; ly : integer) return boolean is
        variable segs : std_logic_vector(6 downto 0); -- g f e d c b a
    begin
        case digit is
            when 0      => segs := "0111111";
            when 1      => segs := "0000110";
            when 2      => segs := "1011011";
            when 3      => segs := "1001111";
            when 4      => segs := "1100110";
            when 5      => segs := "1101101";
            when 6      => segs := "1111101";
            when 7      => segs := "0000111";
            when 8      => segs := "1111111";
            when 9      => segs := "1101111";
            when others => segs := "0000000";
        end case;

        if (segs(0) = '1') and (ly >= 0)  and (ly < 4)  and (lx >= 4)  and (lx < 16) then return true; end if; -- a
        if (segs(1) = '1') and (ly >= 4)  and (ly < 16) and (lx >= 16) and (lx < 20) then return true; end if; -- b
        if (segs(2) = '1') and (ly >= 20) and (ly < 32) and (lx >= 16) and (lx < 20) then return true; end if; -- c
        if (segs(3) = '1') and (ly >= 32) and (ly < 36) and (lx >= 4)  and (lx < 16) then return true; end if; -- d
        if (segs(4) = '1') and (ly >= 20) and (ly < 32) and (lx >= 0)  and (lx < 4)  then return true; end if; -- e
        if (segs(5) = '1') and (ly >= 4)  and (ly < 16) and (lx >= 0)  and (lx < 4)  then return true; end if; -- f
        if (segs(6) = '1') and (ly >= 16) and (ly < 20) and (lx >= 4)  and (lx < 16) then return true; end if; -- g
        return false;
    end function;

    -- Helper function: bold letter 'P' inside 40x72 box
    function letter_p_pixel(lx : integer; ly : integer) return boolean is
    begin
        if (lx >= 0)  and (lx < 10) and (ly >= 0)  and (ly < 72) then return true; end if;
        if (lx >= 10) and (lx < 32) and (ly >= 0)  and (ly < 10) then return true; end if;
        if (lx >= 10) and (lx < 32) and (ly >= 30) and (ly < 40) then return true; end if;
        if (lx >= 30) and (lx < 40) and (ly >= 8)  and (ly < 32) then return true; end if;
        return false;
    end function;

    -- Helper function: bold letter 'V' inside 44x72 box
    function letter_v_pixel(lx : integer; ly : integer) return boolean is
    begin
        if (ly >= 0)  and (ly < 44) and ((lx >= 0 and lx < 10) or (lx >= 34 and lx < 44)) then return true; end if;
        if (ly >= 44) and (ly < 58) and ((lx >= 6 and lx < 16) or (lx >= 28 and lx < 38)) then return true; end if;
        if (ly >= 58) and (ly < 72) and (lx >= 14 and lx < 30) then return true; end if;
        return false;
    end function;

begin

    hdmi_clk <= clk_74m25;

    -- Synchronize push buttons to 74.25 MHz clock domain
    process(clk_74m25, reset_n)
    begin
        if reset_n = '0' then
            btn1_s0 <= '1';
            btn1_s1 <= '1';
            btn2_s0 <= '1';
            btn2_s1 <= '1';
        elsif rising_edge(clk_74m25) then
            btn1_s0 <= launch_p1;
            btn1_s1 <= btn1_s0;
            btn2_s0 <= launch_p2;
            btn2_s1 <= btn2_s0;
        end if;
    end process;

    -- Map encoder inputs to horizontal (1P/2P) and vertical (VS) clamped paddle positions
    process(paddle_x, paddle2_x)
        variable px1, px2, py1, py2 : integer;
    begin
        px1 := to_integer(paddle_x);
        if px1 < 20 then
            pad1_x_clamped <= 20;
        elsif px1 > H_ACTIVE - 20 - PADDLE_W then
            pad1_x_clamped <= H_ACTIVE - 20 - PADDLE_W;
        else
            pad1_x_clamped <= px1;
        end if;

        px2 := to_integer(paddle2_x);
        if px2 < 20 then
            pad2_x_clamped <= 20;
        elsif px2 > H_ACTIVE - 20 - PADDLE_W then
            pad2_x_clamped <= H_ACTIVE - 20 - PADDLE_W;
        else
            pad2_x_clamped <= px2;
        end if;

        -- Vertical mapping for VS mode (scaled across 20..560)
        py1 := (to_integer(paddle_x) * (V_ACTIVE - 40 - VS_PAD_H)) / 1100 + 20;
        if py1 < 20 then
            pad1_y_clamped <= 20;
        elsif py1 > V_ACTIVE - 20 - VS_PAD_H then
            pad1_y_clamped <= V_ACTIVE - 20 - VS_PAD_H;
        else
            pad1_y_clamped <= py1;
        end if;

        py2 := (to_integer(paddle2_x) * (V_ACTIVE - 40 - VS_PAD_H)) / 1100 + 20;
        if py2 < 20 then
            pad2_y_clamped <= 20;
        elsif py2 > V_ACTIVE - 20 - VS_PAD_H then
            pad2_y_clamped <= V_ACTIVE - 20 - VS_PAD_H;
        else
            pad2_y_clamped <= py2;
        end if;
    end process;

    -- Horizontal and vertical sync counters
    process(clk_74m25, reset_n)
    begin
        if reset_n = '0' then
            h_cnt <= 0;
            v_cnt <= 0;
        elsif rising_edge(clk_74m25) then
            if h_cnt = H_TOTAL - 1 then
                h_cnt <= 0;
                if v_cnt = V_TOTAL - 1 then
                    v_cnt <= 0;
                else
                    v_cnt <= v_cnt + 1;
                end if;
            else
                h_cnt <= h_cnt + 1;
            end if;
        end if;
    end process;

    -- Sync & Data Enable generation
    hdmi_hs <= '1' when (h_cnt >= H_ACTIVE + H_FP) and (h_cnt < H_ACTIVE + H_FP + H_SYNC) else '0';
    hdmi_vs <= '1' when (v_cnt >= V_ACTIVE + V_FP) and (v_cnt < V_ACTIVE + V_FP + V_SYNC) else '0';
    hdmi_de <= '1' when (h_cnt < H_ACTIVE) and (v_cnt < V_ACTIVE) else '0';

    -- Main game logic (updated once per frame at start of V-Blank)
    process(clk_74m25, reset_n)
        variable next_x, next_y   : integer;
        variable next_x2, next_y2 : integer;
        variable n_dx1, n_dy1     : integer;
        variable n_dx2, n_dy2     : integer;
        variable tmp_dx, tmp_dy   : integer;
        variable bx, by           : integer;
        variable hit_offset       : integer;
        variable hit1, hit2       : boolean;
        variable idx              : integer;
        variable r_idx            : integer;
        variable spawned          : boolean;
        variable next_bricks      : std_logic_vector(49 downto 0);
        variable btn1_pressed     : boolean;
        variable btn2_pressed     : boolean;
        variable fb               : std_logic;
    begin
        if reset_n = '0' then
            game_state   <= STATE_MENU;
            two_player   <= false;
            menu_sel     <= 1;
            ball_owner   <= 1;
            lives        <= 3;
            score        <= 0;
            p1_score     <= 0;
            p2_score     <= 0;
            ball_x       <= pad1_x_clamped + (PADDLE_W / 2) - (BALL_SZ / 2);
            ball_y       <= PADDLE_Y - BALL_SZ - 2;
            ball_dx      <= 4;
            ball_dy      <= -5;
            ball_waiting <= true;
            b2_x         <= VS_P2_X - BALL_SZ - 4;
            b2_y         <= 360;
            b2_dx        <= -5;
            b2_dy        <= 4;
            b2_waiting   <= true;
            bricks       <= (others => '1');
            respawn_cnt  <= 0;
            lfsr         <= x"ACE1";
            btn1_prev    <= '1';
            btn2_prev    <= '1';
        elsif rising_edge(clk_74m25) then
            if (h_cnt = 0) and (v_cnt = V_ACTIVE) then
                -- Advance 16-bit LFSR every frame for pseudo-random brick respawn
                fb   := lfsr(15) xor lfsr(13) xor lfsr(12) xor lfsr(10);
                lfsr <= lfsr(14 downto 0) & fb;

                btn1_pressed := (btn1_prev = '1') and (btn1_s1 = '0');
                btn2_pressed := (btn2_prev = '1') and (btn2_s1 = '0');
                btn1_prev    <= btn1_s1;
                btn2_prev    <= btn2_s1;

                if game_state = STATE_MENU then
                    -- Left encoder selects 1P, 2P, or VS
                    if pad1_x_clamped < 380 then
                        menu_sel <= 1;
                    elsif pad1_x_clamped < 740 then
                        menu_sel <= 2;
                    else
                        menu_sel <= 3;
                    end if;

                    if btn1_pressed or btn2_pressed then
                        bricks      <= (others => '1');
                        respawn_cnt <= 0;
                        if menu_sel = 1 then
                            two_player   <= false;
                            lives        <= 3;
                            score        <= 0;
                            ball_owner   <= 1;
                            ball_waiting <= true;
                            ball_x       <= pad1_x_clamped + (PADDLE_W / 2) - (BALL_SZ / 2);
                            ball_y       <= PADDLE_Y - BALL_SZ - 2;
                            ball_dx      <= 4;
                            ball_dy      <= -5;
                            game_state   <= STATE_PLAY;
                        elsif menu_sel = 2 then
                            two_player   <= true;
                            lives        <= 3;
                            score        <= 0;
                            ball_owner   <= 1;
                            ball_waiting <= true;
                            ball_x       <= pad1_x_clamped + (PADDLE_W / 2) - (BALL_SZ / 2);
                            ball_y       <= PADDLE_Y - BALL_SZ - 2;
                            ball_dx      <= 4;
                            ball_dy      <= -5;
                            game_state   <= STATE_PLAY;
                        else
                            -- Launch VS Mode
                            p1_score     <= 0;
                            p2_score     <= 0;
                            ball_waiting <= true;
                            b2_waiting   <= true;
                            ball_x       <= VS_P1_X + VS_PAD_W + 4;
                            ball_y       <= pad1_y_clamped + (VS_PAD_H / 2) - (BALL_SZ / 2);
                            ball_dx      <= 5;
                            ball_dy      <= -4;
                            b2_x         <= VS_P2_X - BALL_SZ - 4;
                            b2_y         <= pad2_y_clamped + (VS_PAD_H / 2) - (BALL_SZ / 2);
                            b2_dx        <= -5;
                            b2_dy        <= 4;
                            game_state   <= STATE_VS;
                        end if;
                    end if;

                elsif game_state = STATE_PLAY then
                    if ball_waiting then
                        if ball_owner = 1 then
                            ball_x <= pad1_x_clamped + (PADDLE_W / 2) - (BALL_SZ / 2);
                            ball_y <= PADDLE_Y - BALL_SZ - 2;
                            if btn1_pressed then
                                ball_waiting <= false;
                                ball_dx      <= 4;
                                ball_dy      <= -5;
                            end if;
                        else
                            ball_x <= pad2_x_clamped + (PADDLE_W / 2) - (BALL_SZ / 2);
                            ball_y <= PADDLE_Y - BALL_SZ - 2;
                            if btn2_pressed then
                                ball_waiting <= false;
                                ball_dx      <= -4;
                                ball_dy      <= -5;
                            end if;
                        end if;
                    else
                        next_x      := ball_x + ball_dx;
                        next_y      := ball_y + ball_dy;
                        next_bricks := bricks;
                        hit1        := false;

                        if next_x <= 20 then
                            next_x  := 20;
                            ball_dx <= -ball_dx;
                        elsif next_x >= H_ACTIVE - 20 - BALL_SZ then
                            next_x  := H_ACTIVE - 20 - BALL_SZ;
                            ball_dx <= -ball_dx;
                        end if;

                        if next_y <= 20 then
                            next_y  := 20;
                            ball_dy <= -ball_dy;
                        elsif next_y >= V_ACTIVE - BALL_SZ then
                            if lives > 1 then
                                lives <= lives - 1;
                                if (not two_player) or (ball_owner = 1) then
                                    ball_owner <= 1;
                                    next_x     := pad1_x_clamped + (PADDLE_W / 2) - (BALL_SZ / 2);
                                else
                                    next_x := pad2_x_clamped + (PADDLE_W / 2) - (BALL_SZ / 2);
                                end if;
                                next_y       := PADDLE_Y - BALL_SZ - 2;
                                ball_dx      <= 4;
                                ball_dy      <= -5;
                                ball_waiting <= true;
                            else
                                lives        <= 3;
                                score        <= 0;
                                next_bricks  := (others => '1');
                                ball_owner   <= 1;
                                ball_waiting <= true;
                                next_x       := pad1_x_clamped + (PADDLE_W / 2) - (BALL_SZ / 2);
                                next_y       := PADDLE_Y - BALL_SZ - 2;
                                ball_dx      <= 4;
                                ball_dy      <= -5;
                                game_state   <= STATE_MENU;
                            end if;
                        end if;

                        if (next_y + BALL_SZ >= PADDLE_Y) and (next_y <= PADDLE_Y + PADDLE_H) and
                           (next_x + BALL_SZ >= pad1_x_clamped) and (next_x <= pad1_x_clamped + PADDLE_W) then
                            next_y     := PADDLE_Y - BALL_SZ;
                            ball_dy    <= -5;
                            ball_owner <= 1;
                            hit_offset := (next_x + BALL_SZ / 2) - pad1_x_clamped;
                            if hit_offset < 32 then ball_dx <= -7;
                            elsif hit_offset < 64 then ball_dx <= -4;
                            elsif hit_offset < 96 then
                                if ball_dx < 0 then ball_dx <= -2; else ball_dx <= 2; end if;
                            elsif hit_offset < 128 then ball_dx <= 4;
                            else ball_dx <= 7;
                            end if;
                        elsif two_player and
                              (next_y + BALL_SZ >= PADDLE_Y) and (next_y <= PADDLE_Y + PADDLE_H) and
                              (next_x + BALL_SZ >= pad2_x_clamped) and (next_x <= pad2_x_clamped + PADDLE_W) then
                            next_y     := PADDLE_Y - BALL_SZ;
                            ball_dy    <= -5;
                            ball_owner <= 2;
                            hit_offset := (next_x + BALL_SZ / 2) - pad2_x_clamped;
                            if hit_offset < 32 then ball_dx <= -7;
                            elsif hit_offset < 64 then ball_dx <= -4;
                            elsif hit_offset < 96 then
                                if ball_dx < 0 then ball_dx <= -2; else ball_dx <= 2; end if;
                            elsif hit_offset < 128 then ball_dx <= 4;
                            else ball_dx <= 7;
                            end if;
                        end if;

                        for r in 0 to BRICK_ROWS - 1 loop
                            for c in 0 to BRICK_COLS - 1 loop
                                if not hit1 then
                                    idx := r * BRICK_COLS + c;
                                    if next_bricks(idx) = '1' then
                                        bx := BRICK_X0 + c * BRICK_STEP_X;
                                        by := BRICK_Y0 + r * BRICK_STEP_Y;
                                        if (next_x + BALL_SZ > bx) and (next_x < bx + BRICK_W) and
                                           (next_y + BALL_SZ > by) and (next_y < by + BRICK_H) then
                                            next_bricks(idx) := '0';
                                            hit1             := true;
                                            if score < 999 then score <= score + 1; end if;
                                            if (ball_x + BALL_SZ <= bx) or (ball_x >= bx + BRICK_W) then
                                                ball_dx <= -ball_dx;
                                            else
                                                ball_dy <= -ball_dy;
                                            end if;
                                        end if;
                                    end if;
                                end if;
                            end loop;
                        end loop;

                        if next_bricks = (next_bricks'range => '0') then
                            next_bricks := (others => '1');
                            if (not two_player) or (ball_owner = 1) then
                                next_x := pad1_x_clamped + (PADDLE_W / 2) - (BALL_SZ / 2);
                            else
                                next_x := pad2_x_clamped + (PADDLE_W / 2) - (BALL_SZ / 2);
                            end if;
                            next_y       := PADDLE_Y - BALL_SZ - 2;
                            ball_dx      <= 4;
                            ball_dy      <= -5;
                            ball_waiting <= true;
                        end if;

                        bricks <= next_bricks;
                        ball_x <= next_x;
                        ball_y <= next_y;
                    end if;

                else -- STATE_VS
                    next_bricks := bricks;
                    n_dx1       := ball_dx;
                    n_dy1       := ball_dy;
                    n_dx2       := b2_dx;
                    n_dy2       := b2_dy;
                    next_x      := ball_x;
                    next_y      := ball_y;
                    next_x2     := b2_x;
                    next_y2     := b2_y;
                    hit1        := false;
                    hit2        := false;

                    -- 1. Random brick respawn every 10 seconds
                    if respawn_cnt >= RESPAWN_FRAMES - 1 then
                        respawn_cnt <= 0;
                        r_idx       := to_integer(unsigned(lfsr(5 downto 0))) mod 50;
                        spawned     := false;
                        for k in 0 to 49 loop
                            if (not spawned) and (next_bricks((r_idx + k) mod 50) = '0') then
                                next_bricks((r_idx + k) mod 50) := '1';
                                spawned := true;
                            end if;
                        end loop;
                    else
                        respawn_cnt <= respawn_cnt + 1;
                    end if;

                    -- 2. Player 1 ball (blue)
                    if ball_waiting then
                        next_x := VS_P1_X + VS_PAD_W + 4;
                        next_y := pad1_y_clamped + (VS_PAD_H / 2) - (BALL_SZ / 2);
                        if btn1_pressed then
                            ball_waiting <= false;
                            n_dx1        := 5;
                            n_dy1        := -4;
                        end if;
                    else
                        next_x := ball_x + ball_dx;
                        next_y := ball_y + ball_dy;

                        -- Top/Bottom walls
                        if next_y <= 20 then
                            next_y := 20;
                            n_dy1  := -n_dy1;
                        elsif next_y >= V_ACTIVE - 20 - BALL_SZ then
                            next_y := V_ACTIVE - 20 - BALL_SZ;
                            n_dy1  := -n_dy1;
                        end if;

                        -- Left/Right out of bounds scoring for P1's ball
                        if next_x <= 0 then
                            -- Own ball fell off own side -> lose 1 point
                            if p1_score > 0 then p1_score <= p1_score - 1; end if;
                            ball_waiting <= true;
                            next_x       := VS_P1_X + VS_PAD_W + 4;
                            next_y       := pad1_y_clamped + (VS_PAD_H / 2) - (BALL_SZ / 2);
                        elsif next_x >= H_ACTIVE - BALL_SZ then
                            -- Own ball fell off opponent's side -> gain 1 point
                            if p1_score < 99 then p1_score <= p1_score + 1; end if;
                            ball_waiting <= true;
                            next_x       := VS_P1_X + VS_PAD_W + 4;
                            next_y       := pad1_y_clamped + (VS_PAD_H / 2) - (BALL_SZ / 2);
                        end if;

                        -- P1 & P2 vertical paddle bounces
                        if (next_x <= VS_P1_X + VS_PAD_W) and (next_x + BALL_SZ >= VS_P1_X) and
                           (next_y + BALL_SZ >= pad1_y_clamped) and (next_y <= pad1_y_clamped + VS_PAD_H) then
                            next_x := VS_P1_X + VS_PAD_W;
                            n_dx1  := 5;
                            hit_offset := (next_y + BALL_SZ / 2) - pad1_y_clamped;
                            if hit_offset < 28 then n_dy1 := -6;
                            elsif hit_offset < 56 then n_dy1 := -3;
                            elsif hit_offset < 84 then
                                if n_dy1 < 0 then n_dy1 := -2; else n_dy1 := 2; end if;
                            elsif hit_offset < 112 then n_dy1 := 3;
                            else n_dy1 := 6;
                            end if;
                        elsif (next_x + BALL_SZ >= VS_P2_X) and (next_x <= VS_P2_X + VS_PAD_W) and
                              (next_y + BALL_SZ >= pad2_y_clamped) and (next_y <= pad2_y_clamped + VS_PAD_H) then
                            next_x := VS_P2_X - BALL_SZ;
                            n_dx1  := -5;
                            hit_offset := (next_y + BALL_SZ / 2) - pad2_y_clamped;
                            if hit_offset < 28 then n_dy1 := -6;
                            elsif hit_offset < 56 then n_dy1 := -3;
                            elsif hit_offset < 84 then
                                if n_dy1 < 0 then n_dy1 := -2; else n_dy1 := 2; end if;
                            elsif hit_offset < 112 then n_dy1 := 3;
                            else n_dy1 := 6;
                            end if;
                        end if;

                        -- Vertical brick wall collision (Ball 1)
                        for r in 0 to VS_ROWS - 1 loop
                            for c in 0 to VS_COLS - 1 loop
                                if not hit1 then
                                    idx := r * VS_COLS + c;
                                    if next_bricks(idx) = '1' then
                                        bx := VS_X0 + c * VS_STEP_X;
                                        by := VS_Y0 + r * VS_STEP_Y;
                                        if (next_x + BALL_SZ > bx) and (next_x < bx + VS_BW) and
                                           (next_y + BALL_SZ > by) and (next_y < by + VS_BH) then
                                            next_bricks(idx) := '0';
                                            hit1             := true;
                                            if (ball_y + BALL_SZ <= by) or (ball_y >= by + VS_BH) then
                                                n_dy1 := -n_dy1;
                                            else
                                                n_dx1 := -n_dx1;
                                            end if;
                                        end if;
                                    end if;
                                end if;
                            end loop;
                        end loop;
                    end if;

                    -- 3. Player 2 ball (pink)
                    if b2_waiting then
                        next_x2 := VS_P2_X - BALL_SZ - 4;
                        next_y2 := pad2_y_clamped + (VS_PAD_H / 2) - (BALL_SZ / 2);
                        if btn2_pressed then
                            b2_waiting <= false;
                            n_dx2      := -5;
                            n_dy2      := 4;
                        end if;
                    else
                        next_x2 := b2_x + b2_dx;
                        next_y2 := b2_y + b2_dy;

                        if next_y2 <= 20 then
                            next_y2 := 20;
                            n_dy2   := -n_dy2;
                        elsif next_y2 >= V_ACTIVE - 20 - BALL_SZ then
                            next_y2 := V_ACTIVE - 20 - BALL_SZ;
                            n_dy2   := -n_dy2;
                        end if;

                        -- Left/Right out of bounds scoring for P2's ball
                        if next_x2 <= 0 then
                            -- P2's ball fell off P1's side -> P2 gains 1 point
                            if p2_score < 99 then p2_score <= p2_score + 1; end if;
                            b2_waiting <= true;
                            next_x2    := VS_P2_X - BALL_SZ - 4;
                            next_y2    := pad2_y_clamped + (VS_PAD_H / 2) - (BALL_SZ / 2);
                        elsif next_x2 >= H_ACTIVE - BALL_SZ then
                            -- P2's ball fell off own side -> P2 loses 1 point
                            if p2_score > 0 then p2_score <= p2_score - 1; end if;
                            b2_waiting <= true;
                            next_x2    := VS_P2_X - BALL_SZ - 4;
                            next_y2    := pad2_y_clamped + (VS_PAD_H / 2) - (BALL_SZ / 2);
                        end if;

                        if (next_x2 <= VS_P1_X + VS_PAD_W) and (next_x2 + BALL_SZ >= VS_P1_X) and
                           (next_y2 + BALL_SZ >= pad1_y_clamped) and (next_y2 <= pad1_y_clamped + VS_PAD_H) then
                            next_x2 := VS_P1_X + VS_PAD_W;
                            n_dx2   := 5;
                            hit_offset := (next_y2 + BALL_SZ / 2) - pad1_y_clamped;
                            if hit_offset < 28 then n_dy2 := -6;
                            elsif hit_offset < 56 then n_dy2 := -3;
                            elsif hit_offset < 84 then
                                if n_dy2 < 0 then n_dy2 := -2; else n_dy2 := 2; end if;
                            elsif hit_offset < 112 then n_dy2 := 3;
                            else n_dy2 := 6;
                            end if;
                        elsif (next_x2 + BALL_SZ >= VS_P2_X) and (next_x2 <= VS_P2_X + VS_PAD_W) and
                              (next_y2 + BALL_SZ >= pad2_y_clamped) and (next_y2 <= pad2_y_clamped + VS_PAD_H) then
                            next_x2 := VS_P2_X - BALL_SZ;
                            n_dx2   := -5;
                            hit_offset := (next_y2 + BALL_SZ / 2) - pad2_y_clamped;
                            if hit_offset < 28 then n_dy2 := -6;
                            elsif hit_offset < 56 then n_dy2 := -3;
                            elsif hit_offset < 84 then
                                if n_dy2 < 0 then n_dy2 := -2; else n_dy2 := 2; end if;
                            elsif hit_offset < 112 then n_dy2 := 3;
                            else n_dy2 := 6;
                            end if;
                        end if;

                        for r in 0 to VS_ROWS - 1 loop
                            for c in 0 to VS_COLS - 1 loop
                                if not hit2 then
                                    idx := r * VS_COLS + c;
                                    if next_bricks(idx) = '1' then
                                        bx := VS_X0 + c * VS_STEP_X;
                                        by := VS_Y0 + r * VS_STEP_Y;
                                        if (next_x2 + BALL_SZ > bx) and (next_x2 < bx + VS_BW) and
                                           (next_y2 + BALL_SZ > by) and (next_y2 < by + VS_BH) then
                                            next_bricks(idx) := '0';
                                            hit2             := true;
                                            if (b2_y + BALL_SZ <= by) or (b2_y >= by + VS_BH) then
                                                n_dy2 := -n_dy2;
                                            else
                                                n_dx2 := -n_dx2;
                                            end if;
                                        end if;
                                    end if;
                                end if;
                            end loop;
                        end loop;
                    end if;

                    -- 4. Ball-to-Ball collision (elastic velocity swap)
                    if (not ball_waiting) and (not b2_waiting) then
                        if (next_x + BALL_SZ > next_x2) and (next_x < next_x2 + BALL_SZ) and
                           (next_y + BALL_SZ > next_y2) and (next_y < next_y2 + BALL_SZ) then
                            tmp_dx := n_dx1;
                            tmp_dy := n_dy1;
                            n_dx1  := n_dx2;
                            n_dy1  := n_dy2;
                            n_dx2  := tmp_dx;
                            n_dy2  := tmp_dy;
                            next_x  := next_x + n_dx1;
                            next_y  := next_y + n_dy1;
                            next_x2 := next_x2 + n_dx2;
                            next_y2 := next_y2 + n_dy2;
                        end if;
                    end if;

                    bricks  <= next_bricks;
                    ball_x  <= next_x;
                    ball_y  <= next_y;
                    ball_dx <= n_dx1;
                    ball_dy <= n_dy1;
                    b2_x    <= next_x2;
                    b2_y    <= next_y2;
                    b2_dx   <= n_dx2;
                    b2_dy   <= n_dy2;
                end if;
            end if;
        end if;
    end process;

    -- Pixel RGB Renderer
    process(h_cnt, v_cnt, game_state, menu_sel, two_player,
            pad1_x_clamped, pad2_x_clamped, pad1_y_clamped, pad2_y_clamped,
            ball_x, ball_y, b2_x, b2_y, bricks, lives, score, p1_score, p2_score)
        variable r, c                : integer;
        variable p1_on, p2_on        : boolean;
        variable d_hun, d_ten, d_one : integer;
        variable score_on, life_on   : boolean;
        variable in_1p, in_2p, in_vs : boolean;
        variable bdr_1p, bdr_2p, bdr_vs : boolean;
        variable txt_1p, txt_2p, txt_vs : boolean;
    begin
        if (h_cnt >= H_ACTIVE) or (v_cnt >= V_ACTIVE) then
            hdmi_d <= x"000000";

        elsif game_state = STATE_MENU then
            if (h_cnt < 20) or (h_cnt >= H_ACTIVE - 20) or (v_cnt < 20) or (v_cnt >= V_ACTIVE - 20) then
                hdmi_d <= x"B0B0B0";
            else
                in_1p  := (h_cnt >= MENU_1P_X0) and (h_cnt < MENU_1P_X1) and (v_cnt >= MENU_Y0) and (v_cnt < MENU_Y1);
                bdr_1p := in_1p and ((h_cnt < MENU_1P_X0 + 8) or (h_cnt >= MENU_1P_X1 - 8) or
                                     (v_cnt < MENU_Y0 + 8) or (v_cnt >= MENU_Y1 - 8));
                txt_1p := ((h_cnt >= 210) and (h_cnt < 250) and (v_cnt >= 324) and (v_cnt < 396) and
                           seg7_pixel(1, (h_cnt - 210) / 2, (v_cnt - 324) / 2)) or
                          ((h_cnt >= 270) and (h_cnt < 310) and (v_cnt >= 324) and (v_cnt < 396) and
                           letter_p_pixel(h_cnt - 270, v_cnt - 324));

                in_2p  := (h_cnt >= MENU_2P_X0) and (h_cnt < MENU_2P_X1) and (v_cnt >= MENU_Y0) and (v_cnt < MENU_Y1);
                bdr_2p := in_2p and ((h_cnt < MENU_2P_X0 + 8) or (h_cnt >= MENU_2P_X1 - 8) or
                                     (v_cnt < MENU_Y0 + 8) or (v_cnt >= MENU_Y1 - 8));
                txt_2p := ((h_cnt >= 580) and (h_cnt < 620) and (v_cnt >= 324) and (v_cnt < 396) and
                           seg7_pixel(2, (h_cnt - 580) / 2, (v_cnt - 324) / 2)) or
                          ((h_cnt >= 640) and (h_cnt < 680) and (v_cnt >= 324) and (v_cnt < 396) and
                           letter_p_pixel(h_cnt - 640, v_cnt - 324));

                in_vs  := (h_cnt >= MENU_VS_X0) and (h_cnt < MENU_VS_X1) and (v_cnt >= MENU_Y0) and (v_cnt < MENU_Y1);
                bdr_vs := in_vs and ((h_cnt < MENU_VS_X0 + 8) or (h_cnt >= MENU_VS_X1 - 8) or
                                     (v_cnt < MENU_Y0 + 8) or (v_cnt >= MENU_Y1 - 8));
                txt_vs := ((h_cnt >= 950) and (h_cnt < 994) and (v_cnt >= 324) and (v_cnt < 396) and
                           letter_v_pixel(h_cnt - 950, v_cnt - 324)) or
                          ((h_cnt >= 1014) and (h_cnt < 1054) and (v_cnt >= 324) and (v_cnt < 396) and
                           seg7_pixel(5, (h_cnt - 1014) / 2, (v_cnt - 324) / 2));

                if bdr_1p and (menu_sel = 1) then hdmi_d <= x"FFFFFF";
                elsif bdr_2p and (menu_sel = 2) then hdmi_d <= x"FFFFFF";
                elsif bdr_vs and (menu_sel = 3) then hdmi_d <= x"FFFFFF";
                elsif txt_1p or txt_2p or txt_vs then hdmi_d <= x"FFFFFF";
                elsif in_1p then
                    if menu_sel = 1 then hdmi_d <= x"00A8CC"; else hdmi_d <= x"1B3A4B"; end if;
                elsif in_2p then
                    if menu_sel = 2 then hdmi_d <= x"D61F78"; else hdmi_d <= x"4A1B32"; end if;
                elsif in_vs then
                    if menu_sel = 3 then hdmi_d <= x"FF9500"; else hdmi_d <= x"4A3210"; end if;
                else
                    hdmi_d <= x"101426";
                end if;
            end if;

        elsif game_state = STATE_PLAY then
            if (h_cnt < 20) or (h_cnt >= H_ACTIVE - 20) or (v_cnt < 20) then
                hdmi_d <= x"B0B0B0";
            else
                p1_on := (v_cnt >= PADDLE_Y) and (v_cnt < PADDLE_Y + PADDLE_H) and
                         (h_cnt >= pad1_x_clamped) and (h_cnt < pad1_x_clamped + PADDLE_W);
                p2_on := two_player and
                         (v_cnt >= PADDLE_Y) and (v_cnt < PADDLE_Y + PADDLE_H) and
                         (h_cnt >= pad2_x_clamped) and (h_cnt < pad2_x_clamped + PADDLE_W);

                d_hun := (score / 100) mod 10;
                d_ten := (score / 10) mod 10;
                d_one := score mod 10;
                score_on := false;
                if (v_cnt >= 30) and (v_cnt < 66) then
                    if (h_cnt >= 60) and (h_cnt < 80) then score_on := seg7_pixel(d_hun, h_cnt - 60, v_cnt - 30);
                    elsif (h_cnt >= 88) and (h_cnt < 108) then score_on := seg7_pixel(d_ten, h_cnt - 88, v_cnt - 30);
                    elsif (h_cnt >= 116) and (h_cnt < 136) then score_on := seg7_pixel(d_one, h_cnt - 116, v_cnt - 30);
                    end if;
                end if;

                life_on := false;
                if (v_cnt >= 38) and (v_cnt < 58) then
                    if (lives >= 1) and (h_cnt >= 1140) and (h_cnt < 1160) then life_on := true;
                    elsif (lives >= 2) and (h_cnt >= 1170) and (h_cnt < 1190) then life_on := true;
                    elsif (lives >= 3) and (h_cnt >= 1200) and (h_cnt < 1220) then life_on := true;
                    end if;
                end if;

                if score_on then hdmi_d <= x"FFFFFF";
                elsif life_on then hdmi_d <= x"FF3B30";
                elsif (v_cnt >= ball_y) and (v_cnt < ball_y + BALL_SZ) and
                      (h_cnt >= ball_x) and (h_cnt < ball_x + BALL_SZ) then
                    hdmi_d <= x"FFFFFF";
                elsif p1_on and p2_on then hdmi_d <= x"A855F7";
                elsif p1_on then hdmi_d <= x"00E5FF";
                elsif p2_on then hdmi_d <= x"FF2D95";
                elsif (v_cnt >= BRICK_Y0) and (v_cnt < BRICK_Y0 + BRICK_ROWS * BRICK_STEP_Y) and
                      (((v_cnt - BRICK_Y0) mod BRICK_STEP_Y) < BRICK_H) and
                      (h_cnt >= BRICK_X0) and (h_cnt < BRICK_X0 + BRICK_COLS * BRICK_STEP_X) and
                      (((h_cnt - BRICK_X0) mod BRICK_STEP_X) < BRICK_W) then
                    r := (v_cnt - BRICK_Y0) / BRICK_STEP_Y;
                    c := (h_cnt - BRICK_X0) / BRICK_STEP_X;
                    if bricks(r * BRICK_COLS + c) = '1' then
                        case r is
                            when 0      => hdmi_d <= x"FF3B30";
                            when 1      => hdmi_d <= x"FF9500";
                            when 2      => hdmi_d <= x"FFCC00";
                            when 3      => hdmi_d <= x"34C759";
                            when others => hdmi_d <= x"007AFF";
                        end case;
                    else
                        hdmi_d <= x"101426";
                    end if;
                else
                    hdmi_d <= x"101426";
                end if;
            end if;

        else -- STATE_VS
            -- Top & bottom borders only (left & right are open goals)
            if (v_cnt < 20) or (v_cnt >= V_ACTIVE - 20) then
                hdmi_d <= x"B0B0B0";
            else
                -- P1 score (top-left, cyan) & P2 score (top-right, pink)
                score_on := false;
                if (v_cnt >= 32) and (v_cnt < 68) then
                    if (h_cnt >= 140) and (h_cnt < 160) then
                        score_on := seg7_pixel((p1_score / 10) mod 10, h_cnt - 140, v_cnt - 32);
                    elsif (h_cnt >= 168) and (h_cnt < 188) then
                        score_on := seg7_pixel(p1_score mod 10, h_cnt - 168, v_cnt - 32);
                    end if;
                end if;

                life_on := false;
                if (v_cnt >= 32) and (v_cnt < 68) then
                    if (h_cnt >= 1092) and (h_cnt < 1112) then
                        life_on := seg7_pixel((p2_score / 10) mod 10, h_cnt - 1092, v_cnt - 32);
                    elsif (h_cnt >= 1120) and (h_cnt < 1140) then
                        life_on := seg7_pixel(p2_score mod 10, h_cnt - 1120, v_cnt - 32);
                    end if;
                end if;

                if score_on then
                    hdmi_d <= x"00E5FF"; -- P1 score (cyan)
                elsif life_on then
                    hdmi_d <= x"FF2D95"; -- P2 score (pink)
                -- Player 1 ball (Blue)
                elsif (v_cnt >= ball_y) and (v_cnt < ball_y + BALL_SZ) and
                      (h_cnt >= ball_x) and (h_cnt < ball_x + BALL_SZ) then
                    hdmi_d <= x"007AFF";
                -- Player 2 ball (Pink)
                elsif (v_cnt >= b2_y) and (v_cnt < b2_y + BALL_SZ) and
                      (h_cnt >= b2_x) and (h_cnt < b2_x + BALL_SZ) then
                    hdmi_d <= x"FF2D95";
                -- Player 1 vertical paddle (Left, Cyan)
                elsif (h_cnt >= VS_P1_X) and (h_cnt < VS_P1_X + VS_PAD_W) and
                      (v_cnt >= pad1_y_clamped) and (v_cnt < pad1_y_clamped + VS_PAD_H) then
                    hdmi_d <= x"00E5FF";
                -- Player 2 vertical paddle (Right, Pink)
                elsif (h_cnt >= VS_P2_X) and (h_cnt < VS_P2_X + VS_PAD_W) and
                      (v_cnt >= pad2_y_clamped) and (v_cnt < pad2_y_clamped + VS_PAD_H) then
                    hdmi_d <= x"FF2D95";
                -- Center vertical brick wall
                elsif (h_cnt >= VS_X0) and (h_cnt < VS_X0 + VS_COLS * VS_STEP_X) and
                      (((h_cnt - VS_X0) mod VS_STEP_X) < VS_BW) and
                      (v_cnt >= VS_Y0) and (v_cnt < VS_Y0 + VS_ROWS * VS_STEP_Y) and
                      (((v_cnt - VS_Y0) mod VS_STEP_Y) < VS_BH) then
                    c := (h_cnt - VS_X0) / VS_STEP_X;
                    r := (v_cnt - VS_Y0) / VS_STEP_Y;
                    if bricks(r * VS_COLS + c) = '1' then
                        case c is
                            when 0      => hdmi_d <= x"FF3B30";
                            when 1      => hdmi_d <= x"FF9500";
                            when 2      => hdmi_d <= x"FFCC00";
                            when 3      => hdmi_d <= x"34C759";
                            when others => hdmi_d <= x"007AFF";
                        end case;
                    else
                        hdmi_d <= x"101426";
                    end if;
                else
                    hdmi_d <= x"101426";
                end if;
            end if;
        end if;
    end process;

end architecture rtl;