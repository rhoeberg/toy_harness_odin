package main

import "core:encoding/json"
import "base:runtime"
import "core:net"
import "core:strings"
import "core:fmt"

Message :: struct {
	data: [256]u8,
}


IP :: "127.0.0.1"
PORT :: "11434"
ADDRESS :: IP + ":" + PORT

Harness_Error :: enum {
	None,
}

Error :: union #shared_nil {
	net.Network_Error,
	net.TCP_Send_Error,
	net.TCP_Recv_Error,
	Harness_Error,
	runtime.Allocator_Error,
	json.Marshal_Error,
}

Role :: enum {
	User,
	Assistent,
}

role_string := [Role]string {
		.User = "user",
		.Assistent = "assistant",
}

Harness_Message :: struct {
	role: Role,
	content: string,
}

Harness_Conversation :: struct {
	model: string,
	stream: bool,
	think: bool,
	messages: [dynamic]Harness_Message,
}

// Harness_State :: struct {
	// stream: bool,
// }

ollama_build_http_body :: proc(request: Harness_Conversation) -> (body: string, err: Error) {
	// write body
	sb_body := strings.builder_make()
	strings.write_string(&sb_body, "{\"model\":\"")
	strings.write_string(&sb_body, request.model)
	strings.write_string(&sb_body, "\"")
	strings.write_string(&sb_body, ", \"stream\":")
	strings.write_string(&sb_body, request.stream ? "true" : "false")
	strings.write_string(&sb_body, ", \"think\":")
	strings.write_string(&sb_body, request.think ? "true" : "false")


	strings.write_string(&sb_body, ", \"messages\":[")
	for msg, i in request.messages {
		strings.write_string(&sb_body, "{")
		strings.write_string(&sb_body, "\"role\":\"")
		strings.write_string(&sb_body, role_string[msg.role])
		strings.write_string(&sb_body, "\"")
		strings.write_string(&sb_body, ",\"content\":")
		content := json.marshal(msg.content) or_return
		strings.write_bytes(&sb_body, content)
		strings.write_string(&sb_body, "}")
		if i < len(request.messages)-1 {
			strings.write_string(&sb_body, ",")
		}
	}
	strings.write_string(&sb_body, "]}")

	return strings.to_string(sb_body), nil
}

ollama_build_http_header :: proc(body_len: int) -> (header: string, err: Error) {
	sb := strings.builder_make() or_return
	strings.write_string(&sb, "POST /api/chat HTTP/1.1\r\n")
	strings.write_string(&sb, fmt.tprintf("Host: %s\r\n", ADDRESS))
	strings.write_string(&sb, "Content-Type: application/json\r\n")
	strings.write_string(&sb, fmt.tprintf("Content-Length: %d\r\n", body_len))
	strings.write_string(&sb, "Connection: close\r\n")
	strings.write_string(&sb, "\r\n")
	return strings.to_string(sb), nil
}

build_ollama_request :: proc(request: Harness_Conversation) -> (request_string: string, err: Error) {
	body := ollama_build_http_body(request) or_return
	header := ollama_build_http_header(len(body)) or_return

	// write
	sb := strings.builder_make() or_return
	strings.write_string(&sb, header)
	strings.write_string(&sb, body)

	return strings.to_string(sb), nil
}

send_msg :: proc() -> Error {
	socket := net.dial_tcp(ADDRESS) or_return
	defer net.close(socket)

	request: Harness_Conversation
	request.model = "qwen3:8b"
	request.stream = false
	request.think = true
	append(&request.messages, Harness_Message{.User, "hello world"})
	request_string := build_ollama_request(request) or_return

	// send 
	_ = net.send_tcp(socket, transmute([]u8)request_string) or_return
	
	answer := strings.builder_make() or_return
	tmp_buf: [4096]u8
	for {
		bytes_read := net.recv_tcp(socket, tmp_buf[:]) or_return
		if bytes_read == 0 do break
		strings.write_bytes(&answer, tmp_buf[:bytes_read])
	}

	// print response
	fmt.println(strings.to_string(answer))

	return nil
}

main :: proc() {
	fmt.println("Hello, world!")

	err := send_msg()
	if err != nil {
		fmt.eprintln("send chat:", err)
	}

}
