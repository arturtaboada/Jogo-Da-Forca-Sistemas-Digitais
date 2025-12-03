library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hangman_game is
    port (
        clk     : in std_logic;
        reset   : in std_logic; -- Mapped to Button BTN_EAST
        ps2_clk : in std_logic;
        ps2_data: in std_logic;
        
        -- LCD Control Signals
        lcd_e, lcd_rs, lcd_rw : out std_logic;
        lcd_db : out std_logic_vector(7 downto 0);
        
        -- Debug LEDs (Display Lives count)
        leds : out std_logic_vector(7 downto 0)
    );
end hangman_game;

architecture behavioral of hangman_game is
    
    -- PS/2 Signals
    signal rx_done_tick : std_logic;
    signal dout_ps2 : std_logic_vector(7 downto 0);
    signal key_ascii : std_logic_vector(7 downto 0);
    
    -- LCD Internal Signals
    signal lcd_start : std_logic;
    signal lcd_data_in : std_logic_vector(7 downto 0);
    signal lcd_rs_in : std_logic;
    signal lcd_done : std_logic;
    
    -- Game FSM States
    type game_state_type is (INIT, UPDATE_SCREEN_L1, SEND_L1_CHAR, MOVE_LINE2, UPDATE_SCREEN_L2, SEND_L2_CHAR, WAIT_KEY, CHECK_KEY, GAME_OVER_WIN, GAME_OVER_LOSE);
    signal current_state : game_state_type := INIT;
    
    -- Game Logic Variables: Word "HIENA" (5 letters)
    signal revealed : std_logic_vector(0 to 4) := "00000"; -- '1' if letter is guessed
    signal lives : integer range 0 to 6 := 6;
    signal char_index : integer range 0 to 15 := 0;
    
    -- Secret Word Constant: "HIENA" in ASCII
    type word_array is array(0 to 4) of std_logic_vector(7 downto 0);
    constant SECRET_WORD : word_array := (
        x"48", -- H
        x"49", -- I
        x"45", -- E
        x"4E", -- N
        x"41"  -- A
    );
    
    -- Screen Buffer for Errors (Line 2 of LCD)
    type line2_array is array(0 to 15) of std_logic_vector(7 downto 0);
    signal error_buffer : line2_array := (others => x"20"); -- Initialize with Spaces
    signal error_count : integer range 0 to 15 := 0;

begin

    -- =================================================================
    -- Component Instantiation
    -- =================================================================
    ps2_inst: entity work.ps2_rx
        port map(clk=>clk, reset=>reset, ps2d=>ps2_data, ps2c=>ps2_clk,
                 rx_en=>'1', rx_done_tick=>rx_done_tick, dout=>dout_ps2);

    lcd_inst: entity work.lcd_driver
        port map(clk=>clk, reset=>reset, lcd_start=>lcd_start, lcd_data_in=>lcd_data_in,
                 lcd_rs_in=>lcd_rs_in, lcd_done=>lcd_done, lcd_e=>lcd_e,
                 lcd_rs=>lcd_rs, lcd_rw=>lcd_rw, lcd_db=>lcd_db);

    -- =================================================================
    -- LEDs Output (Lives in Binary)
    -- =================================================================
    leds <= std_logic_vector(to_unsigned(lives, 8));

    -- =================================================================
    -- Main Game FSM
    -- =================================================================
    process(clk, reset)
    begin
        if reset = '1' then
            current_state <= INIT;
            lives <= 6;
            revealed <= "00000";
            error_count <= 0;
            error_buffer <= (others => x"20"); -- Reset buffer to spaces
            
        elsif rising_edge(clk) then
            lcd_start <= '0'; -- Default: do not start LCD transmission
            
            case current_state is
                -- Wait for LCD initialization to complete
                when INIT =>
                    if lcd_done = '1' then
                        current_state <= UPDATE_SCREEN_L1;
                        char_index <= 0;
                    end if;

                -- State: Prepare to update Line 1 (The Word)
                when UPDATE_SCREEN_L1 =>
                    if lcd_done = '1' then
                        if char_index = 0 then
                            -- Command: Move cursor to beginning of Line 1 (0x80)
                            lcd_data_in <= x"80"; lcd_rs_in <= '0'; lcd_start <= '1';
                            current_state <= SEND_L1_CHAR;
                        else
                            current_state <= SEND_L1_CHAR;
                        end if;
                    end if;

                -- State: Send characters for Line 1
                when SEND_L1_CHAR =>
                    if lcd_done = '1' then
                        if char_index < 5 then -- Word length is 5
                            lcd_rs_in <= '1'; -- Data mode
                            lcd_start <= '1';
                            if revealed(char_index) = '1' then
                                lcd_data_in <= SECRET_WORD(char_index); -- Show letter
                            else
                                lcd_data_in <= x"5F"; -- Show Underscore '_'
                            end if;
                            char_index <= char_index + 1;
                        else
                            current_state <= MOVE_LINE2;
                        end if;
                    end if;

                -- State: Move cursor to Line 2
                when MOVE_LINE2 =>
                    if lcd_done = '1' then
                        -- Command: Move cursor to beginning of Line 2 (0xC0)
                        lcd_data_in <= x"C0"; lcd_rs_in <= '0'; lcd_start <= '1';
                        char_index <= 0;
                        current_state <= UPDATE_SCREEN_L2;
                    end if;

                -- State: Prepare to update Line 2 (Errors)
                when UPDATE_SCREEN_L2 =>
                    if lcd_done = '1' then
                        current_state <= SEND_L2_CHAR;
                    end if;

                -- State: Send characters for Line 2
                when SEND_L2_CHAR =>
                    if lcd_done = '1' then
                        if char_index < 16 then -- Line width is 16
                            lcd_rs_in <= '1'; lcd_start <= '1';
                            lcd_data_in <= error_buffer(char_index);
                            char_index <= char_index + 1;
                        else
                            current_state <= WAIT_KEY;
                        end if;
                    end if;

                -- State: Wait for User Input
                when WAIT_KEY =>
                    if lives = 0 then
                        current_state <= GAME_OVER_LOSE;
                    elsif revealed = "11111" then
                        current_state <= GAME_OVER_WIN;
                    elsif rx_done_tick = '1' then
                        -- Key pressed on PS/2
                        -- Check for Break Code (F0). Only process Make Code.
                        if dout_ps2 /= x"F0" then 
                            current_state <= CHECK_KEY;
                        end if;
                    end if;

                -- State: Process Input Key
                when CHECK_KEY =>
                    -- Check if scan code matches any letter in "HIENA"
                    -- Scan Codes: H(33), I(43), E(24), N(31), A(1C)
                    
                    if dout_ps2 = x"33" then revealed(0) <= '1'; -- H
                    elsif dout_ps2 = x"43" then revealed(1) <= '1'; -- I
                    elsif dout_ps2 = x"24" then revealed(2) <= '1'; -- E
                    elsif dout_ps2 = x"31" then revealed(3) <= '1'; -- N
                    elsif dout_ps2 = x"1C" then revealed(4) <= '1'; -- A
                    else
                        -- Incorrect Guess
                        if lives > 0 then
                            lives <= lives - 1;
                            if error_count < 16 then
                                -- Mark error with 'X' (ASCII 0x58) in the buffer
                                error_buffer(error_count) <= x"58"; 
                                error_count <= error_count + 1;
                            end if;
                        end if;
                    end if;
                    
                    -- Refresh screen after processing key
                    current_state <= UPDATE_SCREEN_L1; 

                -- Win State
                when GAME_OVER_WIN =>
                    lives <= 6; -- Keep LEDs lit
                    -- Future improvement: Write "WIN" to LCD here
                    -- Stay here until Reset

                -- Lose State
                when GAME_OVER_LOSE =>
                    lives <= 0; -- LEDs off
                    -- Future improvement: Write "LOSE" to LCD here
                    -- Stay here until Reset

                when others =>
                    current_state <= INIT;
            end case;
        end if;
    end process;

end behavioral;